"""Independent R2 checks on top of the R1 edge and DPI parsers."""
from run_r2 import *
import observe as obs
import numpy as np
from collections import Counter,defaultdict
from bisect import bisect_left
sys.path.insert(0,str(root/'research/v2.1/tools'))
from audit_integrated import checked_log,model_check,tags

def items(log,tag):
    return [{k:int(x) if x.isdecimal() else x for k,x in r.items()} for r in tags(log,tag) if r]
def one(log,tag):
    r,=items(log,tag)
    return r
def num(x):return int(np.count_nonzero(x))
def inside(xs,a,b):
    return xs[bisect_left(xs,(a,)):bisect_left(xs,(b,))]
def totals(xs,field):return sum(x[field] for x in xs)
def measure(p):
    key=p.parent.name
    build,v,gate,c,s=split(key)
    log=checked_log(p/'stdout.log')
    assert one(log,'R2_POLICY')['variant']==v
    result=defaultdict(list)
    base={}
    for tag in ['PHASE10_BASELINE','V21_POLICY','PHASE10_RUNTIME','PHASE11_OBS','SW_VAL_MATRIX_TELEMETRY','DMA_PREDICTOR_SUMMARY']:
        base.update(one(log,tag))
    life=one(log,'CLUSTER_TASK_LIFECYCLE')
    assert base['seed']==s and base['guarded']==int(c not in (526,527)) and base['threshold']==256
    assert base['budget']==(0 if gate=='phase10' else 32768 if c in (4,5) else 24576)
    model_check(log,4 if c in (6,7) else 3,['TinyGPT2','TinyViT'][c%2])
    assert life['id_matched']==base['completions']==base['descriptors']==life['golden_checks']+base['qdma']
    assert one(log,'DESC_PREDICTOR_SUMMARY')['mismatches']==0
    base.update(golden=life['golden_checks'],matched=life['id_matched'])
    if gate=='phase10':
        assert base['descriptors']==[825,807][c%2] and base['matrix_launches']==[192,181][c%2]
        assert base['dma_read_bytes']==[496640,490752][c%2]-(69120 if v>=2 else 0)
        assert base['dma_write_bytes']==[181248,172288][c%2]
    calls=obs.parse_calls(log)
    (a,_),=calls['start']
    (b,_),=calls['stop']
    assert b-a==base['total_cycles']==base['observed_cycles']
    config,e,ports,grants,losses,bursts=obs.transactions(p/'probe.trace')
    assert config=='config 16 8 1 1 0 1 1 1 1 1'
    mask,sf,mat,ev,stall=obs.state_view(e,a,b)
    host,names,leaves=obs.host_view(calls,a,b)
    ds=obs.descriptors(e,calls,leaves,names,grants,a,b)
    assert len(ds)==base['descriptors'] and all((ev[d['issue']-a]&d['wait'])==d['wait'] for d in ds)
    assert all(mask&32768)
    activity=mask&511
    pending=np.zeros(b-a,dtype=np.int32)
    done=np.zeros_like(pending)
    for d in ds:
        pending[d['publish']-a:d['launch']-a]+=1
        done[d['visible']-a:d['consume']-a]+=1
    reason=np.select([activity!=0,mask&4096!=0,pending>0,done>0,mask&2048!=0,host!=0],[0,1,2,3,4,5],default=6)
    labels='busy dependency published completion_visible unknown_queue unpublished unknown'.split()
    def category(k,r,caller):
        if k.startswith('ddr'):return 'DDR'
        if r=='guard':return 'guard'
        if k=='delay':return 'delay'
        if k=='unknown':return k
        if k=='read' and caller in ('poll_dma_done','nma_wait','nma_wait_all') and r not in ('cpl_slot','payload'):return 'poll'
        return 'other_mmio'
    cats=[category(*n) for n in names]
    bins='DDR guard delay unknown poll other_mmio'.split()
    hcat=np.array([bins.index(k) for k in cats])[host]
    def part(u,w):
        loc=slice(u-a,w-a)
        z=mask[loc]
        return dict(cycles=w-u,**dict(zip(bins,map(int,np.bincount(hcat[loc],minlength=6)))),
                    idle=num((z&511)==0),sfu=num(z&2),dma_busy=num(z&32),cp=num(z&64),matrix=num(z&1))
    base.update(part(a,b),start=a,end=b,old_c_B=16*sum(r[1]==3 for r in e['A']),
                direct=sum(not x[1] for x in e['M']),qdma_busy=num((mask&1056)==1056),
                ctrl_only=num(((mask&63)==0)&(activity!=0)),denials=len(losses))
    assert base['matrix']==base['matrix_busy'] and base['DDR']==base['ddr_host_ticks']
    assert sum(base[k] for k in bins)==b-a
    ids,ns=np.unique((host.astype(np.int64)*8+reason)*512+activity,return_counts=True)
    for idx,n in zip(map(int,ids),map(int,ns)):
        j=idx>>12
        result['host_dut'].append(dict(host=names[j][0],role=names[j][1],caller=names[j][2],category=cats[j],
              mask=idx%512,state=labels[(idx>>9)%8],cycles=n))
    assert totals(result['host_dut'],'cycles')==b-a
    edges=[a]+[u for u,l in calls['layer'] if l!=5]+[calls['layer'][-1][0],b]
    assert [l for u,l in calls['layer']]==[1,5,2,5,3,5,4,5]
    for i,(u,w) in enumerate(zip(edges,edges[1:])):
        result['layers'].append(dict(layer=i,start=u,end=w,**part(u,w)))
    for m in items(log,'PHASE10_LAYER_PASS'):
        assert result['layers'][m['layer']]['cycles']==m['cycles']
    axi=sorted((z['issue'],z) for z in bursts if a<=z['issue']<b)
    for channel,field in [('ar','dma_read_bytes'),('aw','dma_write_bytes')]:
        selected=[z for _,z in axi if z['channel']==channel]
        assert totals(selected,'valid_B')==base[field]
        base[channel]=len(selected)
        base[channel+'_beats']=totals(selected,'beats')
    assert len(e['M'])==len(e['N'])==base['loads']+base['stores']
    assert sum(m[1] for m in e['M'])==base['qdma']
    for store in [0,1]:
        for q in [0,1]:
            moves=[m for m in e['M'] if m[1:3]==(q,store)]
            base[('qdma_' if q else 'direct_')+('out_B' if store else 'in_B')]=4*sum(m[-1] for m in moves)
    for direction,field in [('in','dma_read_bytes'),('out','dma_write_bytes')]:
        assert base['direct_'+direction+'_B']+base['qdma_'+direction+'_B']==base[field]
    stages=sorted(calls['nma_rt_stage_to_spad']+calls['nma_rt_read_from_spad'])
    groups=items(log,'R2_GROUP')
    pf=items(log,'R2_PREFLIGHT')
    assert len(groups)==len(calls['nma_ln_rows'])==9 and len(pf)==(9 if v else 0)
    ln=[d for d in ds if d['op']==56]
    sm=[d for d in ds if d['op'] in (50,57)]
    assert len(ln)==144 and len(sm)==256
    for gi,((u,w,n,l,ptr,_),meta) in enumerate(zip(calls['nma_ln_rows'],groups)):
        assert meta['gamma']==ptr and n==meta['rows']==16 and meta['len']==l==64 and meta['has_beta']==1
        assert meta['limit']==(base['budget'] or 524288)-4
        sub=ln[gi*16:gi*16+16]
        assert u<=sub[0]['submit']<sub[-1]['consume']<w
        first=sub[0]
        addresses={first[k]:role for k,role in zip(('src0','src1','bias','dst'),('X','gamma','beta','Y'))}
        assert len(addresses)==4
        block=pf[gi]['block'] if v else 1
        assert block in [1,2,4,8,16]
        for j,d in enumerate(sub):
            assert d['length']==64 and d['flags']==1
            for k in ('src0','src1','bias','dst'):
                assert d[k]==first[k]+(j%block*256 if k in ('src0','dst') else 0)
        span=inside(leaves,u,w)
        wr=Counter(names[k][1] for t,z,k,x,y in span if names[k][0]=='write')
        submits=inside(calls['submit_batch'],u,w)
        waits=inside(calls['nma_wait_all'] if v>2 else calls['nma_wait'],u,w)
        assert len(submits)==len(waits)==wr['doorbell']==wr['cmd_tail']==(16//block if v==4 else 16)
        assert sum(z[2] for z in submits)==16
        alloc=inside(calls['nma_spad_alloc_bytes'],u,w)
        assert len(alloc)==(64 if not v else 4)
        row=dict(group=gi,layer=gi//2+1,**meta,**part(u,w),start=u,end=w,block=block,
                 preflight='PASS' if v else 'original',objects=meta['count']+4,allocations=len(alloc),
                 submits=len(submits),waits=len(waits),tails=wr['cmd_tail'],bells=wr['doorbell'],
                 completions=len(sub),cmd_ticks=sum(z-t for t,z,k,x,y in span if names[k][1]=='cmd_slot'),
                 **{k:first[k] for k in ['src0','src1','bias','dst']})
        result['ln_groups'].append(row)
        seen=Counter()
        for t,z,addr,size,pointer,_ in inside(stages,u,w):
            role=addresses[addr]
            seq=seen[role]
            seen[role]+=1
            if role in ('gamma','beta'):assert pointer==meta[role] and size==256
            else:assert size==block*256
            (start,q,store,ext,spad,words),=inside(e['M'],t,z)
            (finish,),=inside(e['N'],t,z)
            assert not q and spad==addr and words*4==size and store==(role=='Y')
            ax=[r for _,r in inside(axi,t,z)]
            assert ax and totals(ax,'valid_B')==size and all(start<=r['issue']<=r['last']<=r.get('response',r['last'])<=finish for r in ax)
            ls=inside(leaves,t,z)
            part1=part(t,z)
            assert not part1['guard']
            result['traffic'].append(dict(group=gi,role=role,transfer=seq,addr=addr,host_pointer=pointer,
                bytes=size,start=t,end=z,dma_start=start,dma_done=finish,ext=ext,qdma=q,channel=ax[0]['channel'],
                bursts=len(ax),beats=totals(ax,'beats'),valid_B=totals(ax,'valid_B'),first_axi=ax[0]['issue'],
                last_axi=max(r.get('response',r['last']) for r in ax),other_active=num(mask[t-a:z-a]&479),
                config_ticks=sum(y-x for x,y,k,_,_ in ls if names[k][1]=='dma_cfg'),
                **part1))
        assert seen==dict(X=16//block,Y=16//block,gamma=16 if v<2 else 1,beta=16 if v<2 else 1),seen
    for g in result['ln_groups']:
        g['end_cursor']=g['dst']+g['block']*256+base['guarded']*4
        g['footprint']=g['end_cursor']-g['cursor']
        g['alignment_and_guards']=g['footprint']-512*(1+g['block'])
        g['fallback_reason']='none'
        assert g['end_cursor']<=g['limit'] and g['end_cursor']<=base['spad_highwater']
        assert all(g[x]%16==0 for x in ['src0','src1','bias','dst'])
    base['block'],=set(x['block'] for x in result['ln_groups'])
    for k in 'submits waits tails bells completions cmd_ticks cycles allocations'.split():
        base['ln_'+k]=totals(result['ln_groups'],k)
    for label,roles in [('params',['gamma','beta']),('X',['X']),('Y',['Y'])]:
        sel=[r for r in result['traffic'] if r['role'] in roles]
        base[label+'_calls']=len(sel)
        for k in 'bytes valid_B beats bursts cycles DDR dma_busy other_active poll delay config_ticks other_mmio'.split():
            base[label+'_'+k]=totals(sel,k)
    rep=[z for z in result['traffic'] if z['role'] in ('gamma','beta') and z['transfer']]
    obs.validate_intervals([(z['start'],z['end']) for z in rep],a,b)
    base.update(repeat_ticks=totals(rep,'cycles'),repeat_ddr=totals(rep,'DDR'))
    assert base['X_bytes']==base['Y_bytes']==36864 and base['params_bytes']==(73728 if v<2 else 4608)
    assert base['params_calls']==(288 if v<2 else 18)
    if c in (506,507) and s==seed and v<2:
        assert base['repeat_ticks']==79650 and base['repeat_ddr']==34560
    sm_calls=sorted(calls['nma_op_sfu_causal_softmax']+calls['nma_op_sfu_softmax'])
    assert len(sm_calls)==len(sm)
    for i,(u,w,_,_,_,_) in enumerate(sm_calls):
        assert u<=sm[i]['launch']<sm[i]['consume']<w
        assert sm[i]['length']==16
        if i%16:assert sm_calls[i-1][1]==u
        span=inside(leaves,u,w)
        result['softmax'].append(dict(group=i//16,row=i%16,start=u,end=w,**part(u,w),
            cmd_ticks=sum(z-t for t,z,k,x,y in span if names[k][1]=='cmd_slot'),
            payload_ticks=sum(z-t for t,z,k,x,y in span if names[k][1]=='payload'),
            cpl_ticks=sum(z-t for t,z,k,x,y in span if names[k][1] in ('cpl_slot','cpl_head','cpl_tail'))))
    for k in 'cycles guard idle cmd_ticks payload_ticks cpl_ticks'.split():base['sm_'+k]=totals(result['softmax'],k)
    denied={x[0] for x in losses if x[1]=='core'}
    for op,rows in [('ln',ln),('sm',sm)]:
        per=[]
        for i,d in enumerate(rows):
            t=d['launch']
            z=d['done']+1
            loc=slice(t-a,z-a)
            active=sf[loc][mask[loc]&2!=0]
            phases=np.bincount(active&15,minlength=13)
            assert inside(e['stream'],t,z)==[(t,d['op'])]
            gap=t-rows[i-1]['done'] if i%16 else None
            r=dict(**d,kind=op,group=i//16,row=i%16,gap=gap,busy=len(active),
                   launch_interval=t-rows[i-1]['launch'] if i%16 else None,div=num(active&64),sqrt=num(active&32),
                   rsp_gap=num(active&128),port_wait=num(active&256),**{'P'+str(j):int(x) for j,x in enumerate(phases)})
            if op=='ln':
                req=inside(e['operand'],t,z)
                rsp=inside(e['operand_rsp'],t,z)
                got=[x for x in req if x[2]]
                writes=inside(e['output_ln'],t,z)
                assert len(got)==len(rsp)==192 and len(writes)==64
                for j,((tick,seg,ready,addr),(ret,sg,err)) in enumerate(zip(got,rsp)):
                    assert seg==sg==j//64 and not err and ret==tick+2
                    assert addr==d[['src0','src1','bias'][seg]]+(j%64)*4
                assert [x[1] for x in writes]==list(range(d['dst'],d['dst']+256,4))
                assert d['write_B']==256 and d['read_B']==768
                (stats,),=inside(e['statistics'],t,z)
                cand=inside(e['candidate'],t,z)
                first,=[x for x in cand if x[1]]
                r.update(x_last=rsp[63][0],param_last=rsp[-1][0],stats_end=stats,eligible=cand[0][0],
                         advance=first[0],write_first=writes[0][0],write_last=writes[-1][0],
                         param_only=sum(x[2] for x in cand),param_requests=sum(x[1]!=0 for x in req),
                         param_grants=len(got[64:]),param_returns=len(rsp[64:]),competitors=sum(x[0] in denied for x in got[64:]),
                         accepted_writes=len(writes),slack=stats-rsp[-1][0])
                result['ln_rows'].append(r.copy())
            per.append(r)
            result['sfu_phases'].append(r)
        for k in ['busy','port_wait','div','rsp_gap','gap','launch_interval']:
            nums=[r[k] for r in per if r[k]!=None]
            base[op+'_'+k]=sum(nums)
            for q in (50,95):base[f'{op}_{k}_p{q}']=float(np.percentile(nums,q))
        assert len([r for r in per if r['gap']!=None])==len(rows)*15//16
    for k in ['param_only','param_requests','param_grants','param_returns','competitors','accepted_writes']:
        base[k]=totals(result['ln_rows'],k)
    assert base['param_returns']==base['param_grants']==18432
    base['min_slack']=min(r['slack'] for r in result['ln_rows'])
    for op in ['ln','sm']:
        group=[r for r in result['sfu_phases'] if r['kind']==op]
        for k in range(13): base[op+'_P'+str(k)]=totals(group,'P'+str(k))
        base[op+'_fetch_launch']=sum(r['launch']-r['fetch'] for r in group)
        base[op+'_done_visible']=sum(r['visible']-r['done'] for r in group)
    for i,j in zip(ln,ln[1:]):
        if j['seq']==i['seq']+1:assert i['done']<j['launch']
    result['runs']=[base]
    return result

def cache(out,key):
    dest=out/'derived'/(key+'.json')
    if dest.exists():return
    p=passed(out,key)
    assert p
    result=measure(p)
    dest.parent.mkdir(exist_ok=True)
    tmp=dest.with_suffix('.temp')
    tmp.write_text(json.dumps(result))
    tmp.rename(dest)
    print('AUDIT',key,result['runs'][0]['total_cycles'],flush=True)
if __name__=='__main__':
    out=Path(sys.argv[1])
    for p in sorted((out/'runs').glob('probe_*phase*/try*/result.json')):
        if json.loads(p.read_text())['ok']:cache(out,p.parents[1].name)
