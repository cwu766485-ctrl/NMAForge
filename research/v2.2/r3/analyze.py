"""R3 separate observation path. Host intervals and hardware busy independent."""
from pathlib import Path
import sys,os,re,json,csv,math
from collections import Counter,defaultdict,deque
from bisect import bisect_left
import numpy as np
import run_r3
from run_r3 import r2,r1,root
sys.path.insert(0,str(root/'research/v2.1/tools'))
from audit_integrated import checked_log,model_check
sys.path.insert(0,str(root/'research/v2.2/r2'))
from reduce import one,items
import observe as o

def cut(xs,a,b):return xs[bisect_left(xs,(a,)):bisect_left(xs,(b,))]
def n(x):return int(np.count_nonzero(x))
def tag(log,t):return one(log,t)
def span_fits(addr,size,limit=524288):
    assert 0<=addr<limit and 0<size<=limit-addr and addr%4==0
def lifecycle_ok(log):
    assert '[SW_VAL_PASS]' in log and '[SW_VAL_CHECKER_SUMMARY]' in log
    assert all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',log)==['0'] for k in ['WARNING','ERROR','FATAL'])
    assert one(log,'SW_VAL_CHECKER_SUMMARY')['err_cpls']==0
def reduce(p,variant):
    log=checked_log(p/'stdout.log')
    lifecycle_ok(log)
    b={}
    for t in ['PHASE10_BASELINE','PHASE10_RUNTIME','PHASE11_OBS','V21_POLICY','SW_VAL_MATRIX_TELEMETRY','DMA_PREDICTOR_SUMMARY']:
        b.update(tag(log,t))
    life=tag(log,'CLUSTER_TASK_LIFECYCLE')
    ck=tag(log,'SW_VAL_CHECKER_SUMMARY')
    assert b['sw_cpu_macs']==0 and ck['err_cpls']==0 and life['golden_skips']==life['unmatched_completions']==life['duplicate_descriptors']==0
    assert b['sw_useful_macs']==(3538944 if b['model']=='TinyGPT2' else 3343360)
    assert b['sw_issued_macs']==(3538944 if b['model']=='TinyGPT2' else 3346432)
    assert b['outputs']==(4096 if b['model']=='TinyGPT2' else 16)
    assert len(items(log,'PHASE10_LAYER_PASS'))==4
    assert all(x['elements']==1024 for x in items(log,'PHASE10_LAYER_PASS'))
    for k in ('spad_addr_checks','load_data_checks','store_data_checks'):
        assert re.fullmatch(r'[1-9]\d*\(err=0\)',str(b[k]))
    b.update(life_descriptors=life['descriptors'],retired=life['retired'],golden=life['golden_checks'],macro_children=life['macro_children'])
    calls=o.parse_calls(log)
    (a,_),=calls['start'];(z,_),=calls['stop']
    assert z-a==b['total_cycles']==b['observed_cycles']
    # R1 transaction parser assumes no external descriptor ID. Permit ID 0
    # while preserving all ready/valid, response, boundary and priority checks.
    if variant in (9,11):
        source=(root/'research/v2.2/observe.py').read_text().replace('assert ident!=0','assert ident>=0')
        ns={};exec(compile(source,'external_queue_observer','exec'),ns)
        config,e,ports,grants,losses,bursts=ns['transactions'](p/'probe.trace')
    else:config,e,ports,grants,losses,bursts=o.transactions(p/'probe.trace')
    assert config=='config 16 8 1 1 0 1 1 1 1 1'
    mask,sf,mat,events,stall=o.state_view(e,a,z)
    act=mask&511
    labels=o.labels
    if variant in (9,11):
        def external_labels(name,addr,stack):
            if name=='dpi_ddr_write' and 0x8000<=addr<0x9040:return 'ddr_in','cmd_slot_external'
            return labels(name,addr,stack)
        o.labels=external_labels
    try:host,names,leaves=o.host_view(calls,a,z)
    finally:o.labels=labels
    def role(k,r,c):
        if k.startswith('ddr'):return 'command_ddr' if r=='cmd_slot_external' else 'DDR'
        if k=='delay':return 'delay'
        if r in ('cmd_slot','cpl_slot','guard','payload'):return r
        if r in ('cpl_head','cpl_tail'):return 'cpl_control'
        if k=='read' and c in ('nma_wait','nma_wait_all','poll_dma_done'):return 'poll'
        return 'unknown' if k=='unknown' else 'other_mmio'
    roles=[role(*name) for name in names]
    # Parent/child separate ledger. Internal parallel path retains exact R1
    # slot-to-task and lifecycle matcher.
    standard=variant not in (7,10,11)
    if variant==9:
        src=(root/'research/v2.2/observe.py').read_text().replace("names[k][1]=='cmd_slot'","names[k][1]=='cmd_slot_external'")
        src=src.replace("writes[seq*16:seq*16+16]","writes[seq:seq+1]").replace("len(words)==16 and words[0][3]>>16==task and words[0][2]==65536+64*slot","len(words)==1 and words[0][3]==64 and words[0][2]==0x8000+64*slot")
        src=src.replace("len(writes)==16*len(records)","len(writes)==len(records)")
        ext={};exec(compile(src,'external_descriptor_matcher','exec'),ext)
        records=ext['descriptors'](e,calls,leaves,names,grants,a,z)
    else:records=o.descriptors(e,calls,leaves,names,grants,a,z) if standard else []
    pending=np.zeros(z-a,dtype=np.int32); complete=np.zeros_like(pending)
    for d in records:
        pending[d['publish']-a:d['launch']-a]+=1
        complete[d['visible']-a:d['consume']-a]+=1
    reason=np.select([act!=0,mask&4096!=0,pending>0,complete>0,mask&2048!=0,host!=0],
                     [0,1,2,3,4,5],default=6)
    if not standard:reason=np.where(act!=0,0,6)
    state_labels=['busy','dependency','published','visible','unknown_queue','unpublished','unknown']
    data=defaultdict(list)
    for k,count in zip(*np.unique((host.astype(np.int64)*8+reason)*512+act,return_counts=True)):
        j=int(k)>>12
        data['host_dut'].append(dict(host=names[j][0],role=names[j][1],category=roles[j],
            caller=names[j][2],mask=int(k)%512,state=state_labels[(int(k)>>9)%8],cycles=int(count)))
    assert sum(x['cycles'] for x in data['host_dut'])==z-a
    for role1 in set(roles):b['host_'+role1]=sum(x['cycles'] for x in data['host_dut'] if x['category']==role1)
    b.update(start=a,end=z,idle=n(act==0),matrix=n(mask&1),sfu=n(mask&2),dma=n(mask&32),cp=n(mask&64),old_c_B=16*sum(x[1]==3 for x in e['A']))
    starts=cut(e['L'],a,z); finish=defaultdict(deque)
    assert sum(x[2] in (48,49) for x in starts)==b['matrix_launches']
    assert life['retired']==life['descriptors']==ck['completions']
    if variant not in (7,10,11):
        assert life['descriptors']==ck['launches']==b['descriptors']==b['completions']==len(starts)
        assert life['golden_checks']+b['qdma']==life['retired']
    else:
        assert life['macro_children']==256 and ck['launches']==len(starts)
        assert life['golden_checks']+b['qdma']==life['retired']
    if b['budget']==0:
        assert b['matrix_launches']==(192 if b['model']=='TinyGPT2' else 181)
    for t,bits in cut(e['E'],a,z):
        for j in range(8):
            if bits&(1<<j):finish[j].append(t)
    streams={t:op for t,op in cut(e['stream'],a,z)}
    layer_edges=calls['layer']
    # R3 head interval markers encompass QK to scatter.
    heads=zip(calls['head_start'],calls['head_end'],strict=True)
    hh=[]
    for i,((u,l),(w,ll)) in enumerate(heads):
        assert l==ll and a<=u<w<=z
        hh.append((u,w,i))
        loc=slice(u-a,w-a)
        entry=dict(head=i,layer=l,start=u,end=w,cycles=w-u,idle=n(act[loc]==0),sfu=n(mask[loc]&2),dma=n(mask[loc]&32))
        for role1 in set(roles):entry['host_'+role1]=int(sum(v-u1 for u1,v,k,*_ in cut(leaves,u,w) if roles[k]==role1))
        data['heads'].append(entry)
    assert len(hh)==16
    plans=items(log,'R3_HEAD')
    blocks=items(log,'R3_GROUP')
    for i,entry in enumerate(data['heads']):
        if len(plans)==16:
            entry.update(plans[i])
        else:
            entry.update(requested=variant,effective=variant,reason='selected')
        if len(blocks)==16:
            entry.update(block=blocks[i]['block'],resident=blocks[i]['resident'],submit_effective=blocks[i]['effective'])
        else:entry['block']=16 if variant>=4 and variant!=6 else 1
    active_union=np.zeros(z-a,dtype=bool)
    group=-1
    for seq,row in enumerate(starts):
        t,tid,op,m,nn,k,length,flags,src0,src1,bias,dst=row
        eng=o.engine(op)
        stop=finish[eng].popleft()
        assert stop>=t
        if eng!=4:continue
        span_fits(src0,length*4)
        span_fits(dst,length if flags&16 and op in (53,54) else length*4)
        loc=slice(t-a,stop+1-a)
        busy=mask[loc]&2!=0
        assert not np.any(active_union[loc]&busy)
        active_union[loc]|=busy
        phases=sf[loc][busy]
        phasecounts=np.bincount(phases&15,minlength=16)
        sfuport=[x for x in cut(grants,t,stop+1) if x[1] in (2,3)]
        read_B=sum(x[4] for x in sfuport if x[3])
        write_B=sum(x[4] for x in sfuport if not x[3])
        r=dict(seq=seq,task=tid,opcode=op,m=m,n=nn,length=length,flags=flags,src0=src0,dst=dst,
            launch=t,done=stop,busy=n(busy),stream=int(streams.get(t)==op),read_B=read_B,write_B=write_B,
            element_cycles=n(busy)/length,port_wait=n(phases&256),response_gap=n(phases&128),div=n(phases&64),
            sqrt=n(phases&32),draining=n(phases&16),overlap=n(busy&((mask[loc]&509)!=0)),
            exposed=n(busy&((mask[loc]&509)==0)),**{f'P{j}':int(v) for j,v in enumerate(phasecounts)})
        r['layer']=next((l for u,l in reversed(layer_edges) if u<=t),0)
        r['head']=next((i for u,w,i in hh if u<=t<w),-1)
        if standard:r.update({x:records[seq][x] for x in ['submit','publish','fetch','decode','issue','visible','retire','consume','slot','wrap']})
        data['sfu'].append(r)
    assert not any(finish.values())
    b['sfu_unclassified']=n((mask&2!=0)&~active_union)
    assert not n(active_union&((mask&2)==0))
    assert sum(x['busy'] for x in data['sfu'])+b['sfu_unclassified']==b['sfu']
    counts=Counter(x['opcode'] for x in data['sfu'])
    assert counts[56]==144 and counts[50]+counts[57]==256
    for op in counts:
        row=[x for x in data['sfu'] if x['opcode']==op]
        data['sfu_summary'].append(dict(opcode=op,commands=len(row),elements=sum(x['length'] for x in row),**{
            k:sum(x[k] for x in row) for k in ['busy','read_B','write_B','port_wait','response_gap','div','sqrt','draining','stream','overlap','exposed',*(f'P{i}' for i in range(16))]}))
    for name in ['nma_rt_stage_to_spad','nma_rt_read_from_spad']:
        for u,w,addr,size,ptr,stack in calls[name]:
            if not a<=u<w<=z:continue
            head=next((i for x,y,i in hh if x<=u<w<=y),-1)
            ax=[x for x in bursts if u<=x['issue']<w]
            # Attribute transport to the nearest matching physical operand
            # within its lifetime. Unknown remains explicit for packed and
            # queued DMA staging with no matching direct stage.
            if name=='nma_rt_stage_to_spad':
                matches=[(t,op,role) for t,_,op,_,_,_,_,_,sx,sg,sb,dy in starts
                    if w<=t and t-w<100000 for role,p0 in [('src0',sx),('src1',sg),('bias',sb)]
                    if addr<=p0<addr+size]
                peer=min(matches,default=(0,-1,'unknown'))
            else:
                matches=[(t,op,'dst') for t,_,op,_,_,_,_,_,sx,sg,sb,dy in starts
                    if t<=u and u-t<100000 and addr<=dy<addr+size]
                peer=max(matches,default=(0,-1,'unknown'))
            data['traffic'].append(dict(host_ddr_ticks=sum(v-u1 for u1,v,k,*_ in cut(leaves,u,w) if roles[k]=='DDR'),peer_opcode=peer[1],tensor_role=peer[2],direction=name,start=u,end=w,addr=addr,bytes=size,caller='/'.join(stack),head=head,
                dma_bursts=len(ax),axi_B=sum(x['valid_B'] for x in ax)))
    assigned=sum(x['host_ddr_ticks'] for x in data['traffic'])
    if b.get('host_DDR',0)>assigned:
        data['traffic'].append(dict(direction='DDR outside direct stage/read',peer_opcode=-1,tensor_role='qdma_or_unknown',
            head=-1,host_ddr_ticks=b['host_DDR']-assigned,bytes='N/A',caller='queued staging / unknown'))
    assert sum(x['host_ddr_ticks'] for x in data['traffic'])==b.get('host_DDR',0)
    for x in bursts:
        if a<=x['issue']<z:data['axi'].append(x)
    for t,winner,loser,clash in losses:
        if a<=t<z:data['contention'].append(dict(tick=t,winner=winner,loser=loser,clash=clash))
    for x in records:data['queue'].append(x)
    if not standard:
        dd=cut(e['D'],a,z)
        parent_done=cut(e['C'],a,z)
        pp=[i for i,x in enumerate(dd) if x[2]==65]
        assert len(pp)==32
        for gi in range(16):
            i,j=pp[2*gi:2*gi+2]
            assert j==i+1 and dd[i][1]==dd[j][1]
            parent=dd[i][1]
            children=dd[j+1:j+17]
            assert len(children)==16 and [c[1] for c in children]==list(range(0x8000,0x8010))
            assert len(set(c[2] for c in children))==1 and children[0][2] in (50,57)
            cpl,=[x for x in parent_done if x[1]==parent]
            for ri,c in enumerate(children):
                launch,=[r for r in data['sfu'] if c[0]<=r['launch']< (children[ri+1][0] if ri<15 else cpl[0])]
                assert launch['opcode']==c[2] and launch['done']<cpl[0]
                launch.update(task=c[1],parent=parent,child=ri)
                data['macro_children'].append(dict(parent=parent,head=gi,child=ri,task=c[1],decode=c[0],launch=launch['launch'],done=launch['done'],parent_cpl=cpl[0],handoff_decode=dd[j][0],parallel_decode=dd[i][0]))
        for tag1 in ['F','D','L','C','T','Q']:
            for seq,x in enumerate(cut(e[tag1],a,z)):data['queue_event'].append(dict(kind=tag1,seq=seq,tick=x[0],fields=str(x[1:])))
    b.update(ln_rows=counts[56],sm_rows=counts[50]+counts[57],heads_cycles=sum(x['cycles'] for x in data['heads']),
             data_dma_B=sum(x['valid_B'] for x in data['axi'] if x['id']!=0),instruction_B=sum(x['valid_B'] for x in data['axi'] if x['id']==0))
    data['runs']=[b]
    return data

def write(p,rows):
    keys=list(dict.fromkeys(k for r in rows for k in r))
    with p.open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=keys or ['run'],restval='N/A');w.writeheader();w.writerows(rows)

def collect(out):
    cache=out/'r3_derived';cache.mkdir(exist_ok=True)
    for f in sorted((out/'r3_runs').glob('probe_*phase*/try*/result.json')):
        meta=json.loads(f.read_text())
        key=meta['key'];dest=cache/(key+'.json')
        if not meta['ok'] or dest.exists():continue
        try:
            data=reduce(f.parent,meta['variant'])
            tmp=dest.with_suffix(f'.{os.getpid()}.tmp')
            tmp.write_text(json.dumps(data))
            tmp.rename(dest)
            print('AUDIT',key,data['runs'][0]['total_cycles'],flush=True)
        except Exception as ex:
            import traceback
            traceback.print_exc()
            print('AUDIT_FAIL',key,repr(ex),flush=True)
    tables=defaultdict(list)
    for f in cache.glob('*.json'):
        for name,rows in json.loads(f.read_text()).items():tables[name].extend(dict(run=f.stem,**r) for r in rows)
    for name,rows in tables.items():write(out/(name+'.csv'),rows)
if __name__=='__main__':collect(Path(sys.argv[1]))
