"""One immutable stdout per run. Times are integer $time/10, intervals [start,end)."""
from pathlib import Path
import csv, gzip, json, re, sys, math
from collections import Counter,defaultdict
from bisect import bisect_right
import numpy as np
from observe import transactions,parse_calls,host_view,state_view,descriptors
from run_r1 import kit,root,groups,summary
sys.path.insert(0,str(root/'research/v2.1/tools'))
from audit_integrated import checked_log,model_check

def rows(file):
    with file.open(newline='') as f: return list(csv.DictReader(f))

def tagged(log,tag):
    matches=re.findall(r'\['+tag+r'\] (\w+=[^\n]*)',log)
    return [{k:int(v) if v.isdigit() else v for k,v in re.findall(r'(\w+)=([^\s(]+)',line)} for line in matches]

def single(log,tag):
    data=tagged(log,tag)
    assert len(data)==1,(tag,len(data))
    return data[0]

def count(bits):
    return int(np.count_nonzero(bits))

def histogram(values):
    keys,counts=np.unique(values,return_counts=True)
    return {int(k):int(n) for k,n in zip(keys,counts)}

def stats(samples):
    return dict(zip(('n','total','p50','p95','max'),[len(samples),sum(samples),*map(int,np.percentile(samples,[50,95,100],method='higher'))]))

def group_traffic(data,events,ports,grants,losses,bursts):
    for name,c in ports.items():
        assert c['valid']==c['grant']+c['denied']
        data['spad_grants'].append(dict(port=name,responses=c['reads'],latency=2 if c['reads'] else None,**c))
    for key,n in Counter(x[1:] for x in losses).items():
        data['winner_loser'].append(dict(winner=key[0],loser=key[1],mask=key[2],cycles=n))
    if losses:
        begin=losses[0][0]
        for t,w,l,mask in losses:
            if t<=begin+100: data['contention'].append(dict(tick=t,winner=w,loser=l,mask=mask))
    for seq,(launch,done) in enumerate(zip(events['M'],events['N'],strict=True)):
        t,qdma,store,ext,spad,words=launch
        data['dma'].append(dict(seq=seq,start=t,done=done[0],queued=qdma,store=store,ext=ext,spad=spad,bytes=words*4))
    for ch in ['ar','aw']:
        selected=[item for item in bursts if item['channel']==ch]
        if not selected: continue
        for key,n in Counter((a['beats'],a['size'],a.get('outstanding',0)) for a in selected).items():
            data['burst_distribution'].append(dict(channel=ch,beats=key[0],beat_B=key[1],outstanding_at_issue=key[2],n=n))
        for item in selected:
            data['axi_transactions'].append(item)
        data['axi'].append(dict(channel=ch,bursts=len(selected),beats=sum(a['beats'] for a in selected),
            bus_B=sum(a['beats']*a['size'] for a in selected),valid_B=sum(a['valid_B'] for a in selected),
            first_sum=sum(a['first']-a['issue'] for a in selected),last_sum=sum(a['last']-a['issue'] for a in selected),
            beat_holes=sum(a['last']-a['first']+1-a['beats'] for a in selected),
            wait_b=sum(a.get('response',a['last'])-a['last'] for a in selected)))

def matrix_detail(data,events,records,states,start):
    reads=iter(events['A'])
    item=next(reads,None)
    fields='k_hw cache_hits forwards highwater pf_completed pf_overlap pf_wait response_wait arb_wait wb_wait fifo_full write_state'.split()
    prior=set()
    previous=None
    for desc,perf in zip((d for d in records if d['engine']==3),events['H'],strict=True):
        t=desc['launch']
        end=desc['done']
        assert perf[0]==end and desc['k_words']==perf[1]
        loc=slice(t-start,end-start+1)
        mask,sf,mat,ev,stall=states[:,loc]
        selected=mat[mask&1!=0]
        bins=histogram(selected&15)
        counters=Counter()
        if previous!=desc['op_index']:
            prior.clear()
            previous=desc['op_index']
        while item and item[0]<=end:
            tick,kind,prefetch,addr=item
            assert t<=tick
            counters[['a_B','b_B','bias_B','old_c_B'][kind]]+=16
            counters['pf_reads']+=prefetch
            if kind==0:
                if addr in prior: counters['repeat_a_B']+=16
                prior.add(addr)
            item=next(reads,None)
        detail=dict(zip(fields,perf[1:]))
        assert detail['pf_wait']==bins.get(14,0) and detail['write_state']==bins.get(9,0)
        assert sum(bins.values())==desc.get('busy',len(selected))
        assert desc.get('read_B',0)==sum(counters[k] for k in ['a_B','b_B','old_c_B','bias_B'])
        expected=desc['m']*desc['n']*4 if desc['flags']&128 else 0
        assert counters['old_c_B']==expected,(expected,counters)
        data['matrix_fsm'].append(dict(seq=desc['seq'],op_index=desc['op_index'],m=desc['m'],n=desc['n'],
            acc=int(bool(desc['flags']&128)),eligible=int(perf[1]<=16),busy=len(selected),
            live=count(mask&512),drain=bins.get(8,0)-count(mask&512),
            c_write_B=desc['write_B'],acc_writes=counters['old_c_B']//16,
            acc_wait_st9=count(((selected&15)==9)&((selected&48)==16)),
            acc_phase2=count((selected&48)==32),acc_response_phase=count((selected&0x30)==16),
            **{f'st{i}':bins.get(i,0) for i in range(16)},**counters,**detail))
    assert item is None

def classify(data,calls,host,names,leaves,states,start,end,records,events):
    mask,sf,mat,ev,stall=states
    # Sparse intervals projected onto the same model clock, no priority across independent axes.
    activity=mask&511
    opmap=np.zeros(len(mask),dtype=np.int32)
    layers=np.zeros(len(mask),dtype=np.int16)
    for t,layer in calls['layer']:
        layers[t-start:]=layer
    ops=sorted((a,b,k[7:]) for k,spans in calls.items() if k.startswith('nma_op_')
               for a,b,_,_,_,stack in spans if start<=a<end and not any(n.startswith('nma_op_') for n in stack))
    opnames=['unassigned']
    for j,(a,b,name) in enumerate(ops,1):
        assert not np.any(opmap[a-start:b-start])
        opmap[a-start:b-start]=j
        opnames.append(name)
    byop=defaultdict(list)
    for d in records:
        offset=d['launch']-start
        idx=int(opmap[offset])
        d.update(layer=int(layers[offset]),op_index=idx,api=opnames[idx])
        byop[idx].append(d)
        loc=slice(offset,d['done']-start+1)
        bit=[4,4,4,1,2,8,16,32][d['engine']]
        d['busy']=count(mask[loc]&bit)
        d['before']=d['launch']-d['submit']
        d['after']=d['consume']-d['done']
        d['dependency_wait']=count(mask[d['decode']-start:d['launch']-start]&4096)
        d['engine_wait']=count(mask[d['decode']-start:d['launch']-start]&8192)
        d['events_at_issue']=int(ev[d['issue']-start])
        assert d['events_at_issue']&d['wait']==d['wait']
        if d['engine']==4:
            for phase,n in histogram(sf[loc][mask[loc]&2!=0]&15).items():
                d[f'phase{phase}']=n
            d['rsp_gap']=count(sf[loc]&128)
            d['sqrt_wait']=count(sf[loc]&32)
            d['div_wait']=count(sf[loc]&64)
            d['draining']=count(sf[loc]&16)
            d['port_denied']=count(sf[loc]&256)
    for label,nums in [('host',host),('dut',activity),('layer',layers)]:
        for k,n in histogram(nums).items():
            data['cycle_partition'].append(dict(view=label,label='/'.join(names[k]) if label=='host' else k,cycles=n))
    for key,n in histogram((host.astype(np.int64)<<10)+activity).items():
        basic,role,caller=names[key>>10]
        data['host_dut_overlap'].append(dict(host=basic,role=role,caller=caller,mask=key&1023,cycles=n))
    for key,n in Counter(k for a,b,k,x,y in leaves).items():
        data['host_calls'].append(dict(host=names[key][0],role=names[key][1],caller=names[key][2],calls=n))
    for k in range(5):
        data['axi_stalls'].append(dict(channel=['ar','r','aw','w','b'][k],cycles=count(stall&(1<<k))))
    for i in range(9):
        for j in range(i,9):
            data['overlap'].append(dict(bit1=i,bit2=j,cycles=count(((mask>>i)&(mask>>j))&1)))
    for opcode in sorted(set(d['op'] for d in records)):
        items=[r for r in records if r['op']==opcode]
        data['op_breakdown'].append(dict(op=opcode,**stats([x['busy'] for x in items]),
            launch_done=sum(x['done']-x['launch'] for x in items),before_sum=sum(x['before'] for x in items),
            after_sum=sum(x['after'] for x in items),read_B=sum(x.get('read_B',0) for x in items),
            write_B=sum(x.get('write_B',0) for x in items),lengths=str(dict(Counter(x['length'] for x in items)))))
    basic=np.array([n[0] for n in names])[host]
    roles=np.array([n[1] for n in names])[host]
    idle=activity==0
    opgroups=Counter()
    rowid=Counter()
    for idx,(a,b,name) in enumerate(ops,1):
        loc=slice(a-start,b-start)
        descs=byop[idx]
        opgroups[name]+=1
        entry=dict(op_index=idx,api=name,layer=int(layers[a-start]),start=a,end=b,cycles=b-a,
                   desc=len(descs),busy_matrix=count(mask[loc]&1),busy_sfu=count(mask[loc]&2),
                   busy_dma=count(mask[loc]&32),idle=count(idle[loc]),overlap=count((mask[loc]&33)==33),
                   cmd_slot=count(roles[loc]=='cmd_slot'),payload=count(roles[loc]=='payload'),
                   ddr=count(np.isin(basic[loc],['ddr_in','ddr_out'])),
                   submit=sum(a<=x<b for x,*_ in calls['submit_batch']),
                   waits=sum(a<=x<b for k in ['nma_wait','nma_wait_all','poll_dma_done'] for x,*_ in calls[k]))
        for direction,key in [('in','nma_rt_stage_to_spad'),('out','nma_rt_read_from_spad')]:
            stages=[v for v in calls[key] if a<=v[0]<b]
            entry['mmio_'+direction]=sum(v[3] for v in stages if v[3]<256)
            entry['stage_'+direction]=sum(v[3] for v in stages)
        entry['direct']=sum(not u[1] for u in events['M'] if a<=u[0]<b)
        entry['qdma']=sum(r['op']==96 for r in descs)
        entry['mmio_read']=count(basic[loc]=='read')
        entry['mmio_write']=count(basic[loc]=='write')
        entry['delay']=count(basic[loc]=='delay')
        data['api'].append(entry)
        if name in ('sfu_layernorm','sfu_causal_softmax','sfu_softmax'):
            assert len(descs)==1
            d=descs[0]
            row=rowid[name]
            rowid[name]+=1
            d.update(group=row//16,row=row%16)
            data['sfu_rows'].append(dict(**entry,seq=d['seq'],group=row//16,row=row%16,
                pre=d['launch']-a,post=b-d['done'],first_spad=d['first_spad'],last_spad=d['last_spad']))
    for name in opgroups:
        items=[x for x in data['api'] if x['api']==name]
        data['api_stats'].append(dict(api=name,**stats([x['cycles'] for x in items]),
            **{k:sum(x[k] for x in items) for k in list(items[0])[6:]}))
    for seq,stage in enumerate(calls['nma_rt_stage_to_spad']):
        a,b,addr,n,ptr,_=stage
        if not start<=a<end: continue
        idx=int(opmap[a-start])
        if opnames[idx]!='sfu_layernorm': continue
        d=byop[idx][0]
        role={d['src0']:'X',d['src1']:'gamma',d['bias']:'beta'}[addr]
        dma=[u for u in events['M'] if a<=u[0]<b]
        assert len(dma)==1 and dma[0][4:]==(addr,n//4) and n==256
        data['ln_inputs'].append(dict(group=d['group'],row=d['row'],role=role,spad=addr,source=ptr,
            start=a,end=b,cycles=b-a,ddr=dma[0][3],bytes=n,idle=count(idle[a-start:b-start])))
    for g in range(9):
        for role in ['gamma','beta']:
            sel=[x for x in data['ln_inputs'] if x['group']==g and x['role']==role]
            assert len(sel)==16 and len(set(x['source'] for x in sel))==1
    assert sum(rowid.values())==400 and rowid['sfu_layernorm']==144
    for direction,kind in [('in','write'),('out','read')]:
        assert 4*sum(names[i][:2]==(kind,'payload') for _,_,i,*_ in leaves)==data['cases'][0]['mmio_payload_'+direction]
    for tag,direction in [('nma_rt_stage_to_spad','in'),('nma_rt_read_from_spad','out')]:
        for u,v,addr,n,ptr,stack in calls[tag]:
            if not start<=u<end: continue
            idx=int(opmap[u-start])
            data['stages'].append(dict(op_index=idx,api=opnames[idx],direction=direction,start=u,end=v,
                addr=addr,n=n,host_object=ptr,cycles=v-u,mmio=int(n<256)))
    for d in data['sfu_rows']:
        if d['api']=='sfu_layernorm':
            y=[x for x in data['stages'] if x['op_index']==d['op_index'] and x['direction']=='out']
            assert len(y)==1 and y[0]['addr']==records[d['seq']]['dst'] and y[0]['n']==256
    for axis,flag in [('op_index',opmap)]:
        assert count(flag==0)+sum(e['cycles'] for e in data['api'])==end-start
    for d in data['dma']:
        d['op_index']=int(opmap[d['start']-start])
        d['busy']=count(mask[d['start']-start:d['done']-start+1]&32)
    assert sum(d['busy'] for d in data['dma'])==count(mask&32)
    assert sum(d['busy'] for d in records if d['engine']==4)==count(mask&2)
    assert sum(d['busy'] for d in records if d['engine']==6)==count(mask&16)
    assert count(host==0)==0
    return basic,roles,opmap,opnames

def parse_one(path):
    log=checked_log(path/'stdout.log')
    gate,cid=path.name.split('_case')
    cid=int(cid)
    result=json.loads((path/'result.json').read_text())
    assert result[2] and result[:2]==[gate,cid]
    calls=parse_calls(log)
    config,events,ports,grants,losses,bursts=transactions(path/'probe.trace')
    assert config=='config 16 8 1 1 0 1 1 1 1 1'
    data=defaultdict(list)
    group_traffic(data,events,ports,grants,losses,bursts)
    case=dict(gate=gate,cid=cid,status='PASS',seed=20261218,config=config)
    data['cases'].append(case)
    if gate=='phase10_scan':
        scans=tagged(log,'PHASE10_BATCH')+tagged(log,'PHASE10_THRESHOLD')
        assert len(scans)==(1 if cid>=6 else 7)
        for (a,_),(b,_),row in zip(calls['start'],calls['stop'],scans,strict=True):
            assert b-a==row['cycles']
            if cid>=6:
                assert row['descriptors']==row['completions']==128
                row['cycles_per_task']=row['cycles']/128
                counts=[n for t,v,n,*_ in calls['submit_batch'] if a<=t<b]
                assert sum(counts)==128 and set(counts)=={row['batch']}
                row['batches']=len(counts)
                row['slot_writes']=sum(65536<=addr<73728 for u,v,addr,*_ in calls['dpi_write32_checked'] if a<=u<b)
                assert row['slot_writes']==2048
            else:
                for ch in ['ar','aw']:
                    traffic=[d for d in bursts if d['channel']==ch and a<=d['issue']<b]
                    row[ch+'_bus_B']=sum(d['beats']*d['size'] for d in traffic)
                    row[ch+'_valid_B']=sum(d['valid_B'] for d in traffic)
                row['padded_B']=(row['bytes']+3)//4*4
                row['dma_words_B']=sum(d[5]*4 for d in events['M'] if a<=d[0]<b and not d[2])
                assert row['dma_words_B']==(row['padded_B'] if row['bytes']>=row['threshold'] else 0)
            data['scan'].append(dict(start=a,end=b,**row))
        return data
    if gate=='phase21_gemm':
        a=calls['phase21_check_gemm'][0][0]
        b=calls['phase21_check_gemm'][-1][1]
    else:
        (a,_),=calls['start']
        (b,_),=calls['stop']
    states=state_view(events,a,b)
    mask,sf,mat,ev,stall=states
    host,names,leaves=host_view(calls,a,b)
    rec=descriptors(events,calls,leaves,names,grants,a,b)
    data['descriptor_timeline']=rec
    if gate=='phase21_gemm':
        checks=tagged(log,'V21_GEMM_PASS')
        assert len(checks)==6 and '[V21_BOUNDARY_PASS]' in log
        for i,(begin,end,m,n,k,_) in enumerate(calls['gemm_optimized']):
            items=[d for d in rec if begin<=d['launch']<end]
            for d in items: d['op_index']=i
            if i%2: continue
            test=checks[i//2]
            assert test['cycles']==end-begin and test['K']==k and test['descriptors']==len(items)
            sizes=[d['k_words'] for d in items if d['op']==48]
            mac=sum(d['m']*d['n']*d['k_words']*4 for d in items if d['op']==48)
            assert mac==m*n*k
            sl=slice(begin-a,end-a)
            limit=64 if test['policy']==2 else 256
            step=limit
            while step>16 and k%step: step//=2
            hist=next(r for r in rows(root/'research/v2.1/evidence/round3/boundary_gemm.csv') if int(r['case_id'])==cid and int(r['K'])==k)
            assert int(hist['cycles'])==test['cycles']
            data['boundary'].append(dict(**test,step=step,parts=len(sizes)//6,k_words=sizes[:len(sizes)//6],
                mixed_desc=6*math.ceil(k/limit)+sum(x['op']==96 for x in items),
                useful=m*n*k,issued=mac,old_c_B=sum(16 for t,kind,*_ in events['A'] if begin<=t<end and kind==3),
                axi_stalls=count(stall[sl]),matrix=count(mask[sl]&1),dma=count(mask[sl]&32)))
        matrix_detail(data,events,rec,states,a)
        return data
    dyn=single(log,'PHASE10_BASELINE')
    policy=single(log,'V21_POLICY')
    obs=single(log,'PHASE11_OBS')
    runtime=single(log,'PHASE10_RUNTIME')
    checker=single(log,'CLUSTER_TASK_LIFECYCLE')
    dma=single(log,'DMA_PREDICTOR_SUMMARY')
    telemetry=single(log,'SW_VAL_MATRIX_TELEMETRY')
    model_check(log,dyn['mode'],dyn['model'])
    assert checker['golden_checks']+dma['qdma']==len(rec)==obs['descriptors']==obs['completions']==checker['retired']
    assert dyn['total_cycles']==obs['observed_cycles']==b-a
    assert count(mask&1)==dyn['matrix_busy'] and count(mask&512)==dyn['matrix_mac_cycles']
    assert count((mask&33)==33)==obs['matrix_overlap']
    assert len(events['W'])==sum(1 for t,i,addr,read,size in grants if i==3 and not read)
    assert sum(x[5]*4 for x in events['M'] if not x[2])==dyn['dma_read_bytes']==obs['axi_dma_read_bus']
    assert sum(x[5]*4 for x in events['M'] if x[2])==dyn['dma_write_bytes']==obs['axi_dma_write_valid']
    for item in data['axi']:
        assert item['valid_B']==dyn['dma_read_bytes' if item['channel']=='ar' else 'dma_write_bytes']
    for kind,field in [('read','mmio_reads'),('write','mmio_writes')]:
        assert sum(names[idx][0]==kind for _,_,idx,*_ in leaves)==dyn[field]
    assert sum(names[idx][1]=='cmd_slot' for _,_,idx,*_ in leaves)==16*len(rec)
    dma.pop('err',None)
    case.update(dyn,**obs,**runtime,**policy,**telemetry,**dma)
    assert dyn['mode']==(cid%100//2 if gate=='phase10' else (4 if cid in [6,7] else 3))
    assert dyn['model']==('TinyViT' if cid%2 else 'TinyGPT2')
    assert (dyn['guarded'],dyn['threshold'],dyn['seed'])==(1,256,20261218)
    assert np.all(mask&32768) and all(q[-1]==65 for q in events['Q'] if a<=q[0]<b)
    assert all(a<=u[0]<=v[0]<b for u,v in zip(events['M'],events['N'],strict=True))
    assert all(a<=t<b for t,*_ in grants)
    assert all(a<=t<b for t,*_ in events['response'])
    assert all(a<=d['issue']<=d.get('response',d['last'])<b for d in bursts)
    cfg={addr:val for t,_,addr,val,*_ in calls['dpi_write32_checked'] if t<a}
    assert cfg[136]==cfg[152]==65 and cfg[172]&2
    for tag,val in result[5].items():
        src,key=tag.split('.')
        if src=='PHASE8_PROTOCOL_HITS': continue
        case['uvm_'+('dma_' if src=='DMA_PREDICTOR_SUMMARY' else '')+key]=val
    case.update(mmio_total=dyn['mmio_reads']+dyn['mmio_writes'],profile='asic_product',
                padding_macs=dyn['sw_issued_macs']-dyn['sw_useful_macs'])
    if gate=='phase10':
        variant={1:'exact',2:'k64',4:'roll_k64',5:'k256'}[cid//100]
        history=next(t for t in rows(root/'research/v2.1/evidence/round4/model_cases.csv') if t['variant']==variant and int(t['case_id'])==cid%100)
    else:
        history=rows(root/'research/v2.1/evidence/round3/budget_cases.csv')[cid]
    compared=[k for k in history if k in case and k not in ('mode','status') and history[k]!='N/A']
    drift=[k for k in compared if str(case[k])!=history[k]]
    assert not drift,drift
    case['history_fields']=len(compared)
    basic,roles,opmap,opnames=classify(data,calls,host,names,leaves,states,a,b,rec,events)
    matrix_detail(data,events,rec,states,a)
    delays=[(u,v,n) for u,v,n,*_ in calls['dpi_delay_ticks'] if a<=u<b]
    assert sum(n for u,v,n in delays)==dyn['poll_delay_cycles']
    assert all(v-u==n-1 for u,v,n in delays)
    case['actual_delay']=count(basic=='delay')
    assert case['actual_delay']==sum(v-u for u,v,n in delays)
    assert count(roles=='guard')==runtime['validation_ticks']
    assert count((basic=='ddr_in')|(basic=='ddr_out'))==runtime['ddr_host_ticks']
    assert sum(end-begin for name in ('poll_dma_done','nma_wait','nma_wait_all') for begin,end,*_ in calls[name] if a<=begin<b)==dyn['cpu_wait_cycles']
    assert sum(d['busy'] for d in rec if d['op']==48)==dyn['matrix_busy']
    assert sum(d['cycles'] for d in data['cycle_partition'] if d['view']=='dut')==b-a
    assert sum(d['cycles'] for d in data['host_dut_overlap'])==b-a
    for layer in tagged(log,'PHASE10_LAYER_PASS'):
        assert sum(r['cycles'] for r in data['cycle_partition'] if r['view']=='layer' and r['label']==layer['layer'])==layer['cycles']
    case.update(start=a,end=b,all_idle=count((mask&511)==0),sfu=count(mask&2),dma_busy=count(mask&32),
        busy_overlap_mac=count((mask&544)==544),ctrl_only=count(((mask&63)==0)&((mask&448)!=0)),
        published_engine_idle=count(((mask&63)==0)&(mask&2048!=0)),dep_wait=count(mask&4096),
        full=count(mask&16384),mac_drain=count((mat&15==8)&(mask&512==0)),
        old_c_B=sum(r.get('old_c_B',0) for r in data['matrix_fsm']),
        repeat_a_B=sum(r.get('repeat_a_B',0) for r in data['matrix_fsm']),
        cache_hits=sum(r['cache_hits'] for r in data['matrix_fsm']),
        direct=sum(not d['queued'] for d in data['dma']),cmd_cycles=count(roles=='cmd_slot'),
        mmio=count((basic=='read')|(basic=='write')),submit_batches=len(set(x['submit'] for x in rec)))
    case['c_write_B']=sum(r['c_write_B'] for r in data['matrix_fsm'])
    case['a_B']=sum(r.get('a_B',0) for r in data['matrix_fsm'])
    case['b_B']=sum(r.get('b_B',0) for r in data['matrix_fsm'])
    data['memory_traffic'].append({k:case[k] for k in ['a_B','b_B','old_c_B','repeat_a_B','c_write_B','dma_read_bytes','dma_write_bytes','mmio_payload_in','mmio_payload_out']})
    sensitivity(data,states,basic,roles,opmap,opnames,a,b,leaves,names)
    return data

def save(out,results):
    tables=defaultdict(list)
    for run,data in results.items():
        for table,items in data.items():
            for item in items: tables[table].append(dict(run=run,**item))
        tables['checks'].append(dict(run=run,runner='PASS',severity='0/0/0',audit='PASS'))
    for table,items in tables.items():
        keys=list(dict.fromkeys(k for row in items for k in row))
        dest=out/(table+'.csv')
        handle=dest.open('w',newline='') if table!='descriptor_timeline' else gzip.open(str(dest)+'.gz','wt',newline='')
        with handle as f:
            writer=csv.DictWriter(f,keys)
            writer.writeheader()
            writer.writerows(items)

def sensitivity(data,states,basic,roles,opmap,opnames,start,end,leaves,names):
    """Conservative isolated replay. Keep parallel clusters intact, shift later intervals."""
    mask=states[0]
    size=end-start
    idle=(mask&511)==0
    published=(mask&2048)!=0
    checkpoint=np.zeros(size+1,dtype=np.int64)
    for row in data['descriptor_timeline']:
        for k in ('submit','slot_end','publish','fetch','decode','issue','launch','done','cpl_start','retire','visible','consume'):
            checkpoint[row[k]-start]+=1
    checkpoint[-1]=1
    for d in data['dma']:
        for k in ('start','done'): checkpoint[d[k]-start]+=1
    checkpoints=np.flatnonzero(checkpoint)
    assert np.array_equal(np.cumsum(np.diff(np.r_[0,checkpoints])),checkpoints)
    for tag,bit in [('unpublished',idle&~published),('published',idle&published)]:
        for k in np.unique(roles[bit]):
            data['idle'].append(dict(reason=tag,role=k,cycles=count(bit&(roles==k))))
    # Compress serial intervals only. The reusable LN transfer is a whole blocking
    # operation, including the DMA and its own polling, once per redundant input.
    ddr=(basic=='ddr_in')|(basic=='ddr_out')
    spare=idle&~published
    ln=np.zeros(size,dtype=bool)
    for row in data['ln_inputs']:
        if row['row'] and row['role']!='X':
            sl=slice(row['start']-start,row['end']-start)
            assert not np.any(mask[sl]&479) and not np.any(ln[sl])
            ln[sl]=True
    targets={'host_ddr':ddr,'host_cmd_slot':roles=='cmd_slot','host_payload':roles=='payload',
             'host_mmio':(basic=='read')|(basic=='write'),'reuse_ln':ln}
    for tag,raw in targets.items():
        eligible=raw if tag=='reuse_ln' else raw&spare
        padding=np.diff(np.r_[0,eligible.astype(np.int8),0])
        starts=np.flatnonzero(padding==1)
        stops=np.flatnonzero(padding==-1)
        durations=stops-starts
        assert durations.sum()==count(eligible)
        for pct in [0,25,50,100]:
            saved=durations*pct//100
            i=np.searchsorted(stops,checkpoints,'right')
            partial=np.maximum(0,checkpoints-np.r_[starts,size][i])*pct//100
            shifted=checkpoints-np.r_[0,saved.cumsum()][i]-partial
            assert np.all(np.diff(shifted)>=0)
            assert pct or np.array_equal(shifted,checkpoints)
            scenario(data,tag,pct,size,int(saved.sum()),count(raw),count(eligible),len(starts))
    # Only isolated SFU commands. Preserve the last successful polling iteration
    # and phase by dropping complete observed status/queue/delay loops.
    polls=[a for a,b,k,x,y in leaves if names[k][:2]==('read','status') and names[k][2] in ('nma_wait','nma_wait_all')]
    for tag,opcodes in [('hw_ln',[56]),('hw_softmax',[50,57]),('hw_post',[53,54]),('hw_gemm_post',[53,54]),('hw_residual',[52])]:
        samples=[]
        for d in data['descriptor_timeline']:
            if d['op'] not in opcodes or tag=='hw_gemm_post' and d['api']!='int8_gemm_post': continue
            sl=slice(d['launch']-start,d['done']-start)
            assert not np.any(mask[sl]&61)
            left=bisect_right(polls,d['launch'])
            right=bisect_right(polls,d['consume'])
            periods=np.diff(polls[left:right])
            if len(periods) and np.all(periods==periods[0]):
                samples.append((d['busy'],int(periods[0]),len(periods)))
        for pct in [0,25,50,100]:
            saved=sum(period*min(n,(busy*pct)//(100*period)) for busy,period,n in samples)
            scenario(data,tag,pct,size,saved,sum(d['busy'] for d in data['descriptor_timeline'] if d['op'] in opcodes and (tag!='hw_gemm_post' or d['api']=='int8_gemm_post')),
                     sum(v[0] for v in samples),len(samples))
    for d in data['descriptor_timeline']:
        if d['signal']:
            matching=next(v for v in data['descriptor_timeline'] if v['seq']>d['seq'] and v['wait']==d['signal'])
            assert matching['src1']==d['dst'] and matching['issue']>d['done']
            assert matching['clear']==d['signal']
            changes=states[3,d['done']-start:matching['launch']-start+2]
            assert np.any(changes&d['signal']) and not changes[-1]&d['signal']
            data['events'].append(dict(qdma=d['seq'],signal=d['signal'],done=d['done'],
                visible=d['done']+int(np.argmax((changes&d['signal'])!=0)),
                issue=matching['issue'],matrix=matching['seq'],slot_addr=d['dst'],consumed=d['consume']))
    assert len(data['events'])==data['cases'][0]['qdma']
    from intervals import explain
    explain(data,states,basic,roles,start,end,leaves,names)

def scenario(data,tag,pct,size,saved,raw,eligible,n):
    data['sensitivity'].append(dict(target=tag,pct=pct,samples=n,observed=raw,eligible=eligible,
        cut_model=saved,cycles=size-saved,reduction=saved/size,speedup=size/(size-saved)))

def run(out):
    results={}
    cache=out/'derived'
    cache.mkdir(exist_ok=True)
    for gate,cid in sum(groups,[]):
        name=f'{gate}_case{cid}'
        path=out/'probe'/name
        if not (path/'result.json').exists(): continue
        target=cache/(name+'.json')
        if not target.exists() or target.stat().st_mtime<max((kit/f).stat().st_mtime for f in ['analyze.py','observe.py','intervals.py']):
            print(name,flush=True)
            data=parse_one(path)
            target.write_text(json.dumps(data,default=int))
        results[name]=json.loads(target.read_text())
    save(out,results)
    print('audited',len(results))

if __name__=='__main__': run(Path(sys.argv[1]).resolve())
