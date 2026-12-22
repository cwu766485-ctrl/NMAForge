"""Reuse checked R4 observer; extend actual external shape and ownership ledgers."""
from pathlib import Path
from collections import Counter,defaultdict,deque
import csv,json,os,re,sys
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'r4'))
import analyze_r4 as old
from analyze_r4 import o,one,items,write,queue_audit,ffn_audit,load_queue
source=old.source.replace("assert b['matrix_launches']==(192 if b['model']=='TinyGPT2' else 181)",
    "assert b['matrix_launches']==(192 if b['model']=='TinyGPT2' else 181)-3*sum(x[2]==48 and x[4]==64 for x in starts)")
ns={'__name__':'r5_reducer'}
exec(compile(source,'r5_reducer','exec'),ns)
def trace(p):
    launches=[];done=defaultdict(deque);grants=[]
    with p.open() as f:
        for line in f:
            v=line.split()
            if v[1:2]==['L']:launches.append(tuple(map(int,(v[0],*v[2:]))))
            elif v[1:2]==['E']:
                t,bits=map(int,(v[0],v[2]))
                for j in range(8):
                    if bits&(1<<j):done[j].append(t)
            elif v[1:2]==['P']:
                t=int(v[0]);req=int(v[2],16);client=(req>>7).bit_length()-1
                grants.append((t,client,int(v[5],16),int(v[6]),int(v[4])))
    return launches,done,grants
def word_addresses(gg,a,z,lo,hi):
    words=[]
    for t,client,strobe,addr,read in gg:
        if not a<=t<=z or read or client not in (2,3):continue
        for w in range(4 if client==3 else 1):
            if (strobe>>(4*w))&15==15 and lo<=addr+4*w<hi:words.append(addr+4*w)
    return words
def exact_words(actual, expected):
    assert Counter(actual)==Counter(expected),(len(actual),len(set(actual)),len(expected))
def read_words(grants,a,z):
    return [addr+4*w for t,client,strobe,addr,read in grants if a<=t<=z and read and client in (2,3)
            for w in range(4 if client==3 else 1)]
def residual_audit(x,reads,writes,requested_shift,observed_shift):
    exact_words(reads,list(range(x['a'],x['a']+4096,4))+list(range(x['b'],x['b']+4096,4)))
    exact_words(writes,list(range(x['c'],x['c']+4096,4)))
    if observed_shift is not None:assert requested_shift==observed_shift
def next_ln_audit(x,ln):
    assert len(ln)==16 and [y['a'] for y in ln]==list(range(x['c'],x['c']+4096,256))
def reduce(f):
    meta=json.loads(f.read_text()); p=f.parent
    data=ns['reduce'](p,9 if meta['external_only'] else 11)
    b=data['runs'][0];log=(p/'stdout.log').read_text()
    for burst in data['axi']:
        if burst['id']==0:
            assert burst['channel']=='ar' and burst['size']==16 and burst['beats']==4
            assert 0x8000<=burst['addr']<0x9040 and burst['addr']%64==0
    assert b['sfu_unclassified']==0
    life=one(log,'CLUSTER_TASK_LIFECYCLE');ck=one(log,'SW_VAL_CHECKER_SUMMARY')
    assert life['reset_abandoned']==life['partial_reset']==0
    a,z=b['start'],b['end']
    queue_audit(load_queue(p/'probe.trace',a,z),life['retired'],ck['launches'],life['epoch'])
    calls=o.parse_calls(log)
    ll,dd,gg=trace(p/'probe.trace')
    launches=[x for x in ll if a<=x[0]<z]
    for eng,d in dd.items():dd[eng]=deque(t for t in d if a<=t<z)
    spans=[]
    for t,tid,op,m,n,k,length,flags,sa,sb,bias,dst in launches:
        eng=o.engine(op);end=dd[eng].popleft()
        assert end>=t
        spans.append(dict(t=t,end=end,tid=tid,op=op,m=m,n=n,k=k,length=length,flags=flags,a=sa,b=sb,bias=bias,c=dst))
    assert not any(dd.values())
    mat=[x for x in spans if x['op'] in (48,49)]
    assert sum(x['m']*x['n']*x['k']*4 for x in mat)==b['launch_shape_macs']==b['retired_shape_macs']
    wide=[x for x in mat if x['n']==64 and x['m']==16]
    data['matrix_shapes']=[]
    for x in mat:
        data['matrix_shapes'].append(x|{'internal_tiles':((x['m']+15)//16)*((x['n']+15)//16),
                    'macs':x['m']*x['n']*x['k']*4})
    for x in wide:
        assert x['op']==48 and x['k'] in (16,64) and not x['flags'] and not x['bias']
        lo=x['c']; words=word_addresses(gg,x['t'],x['end'],0,2**32)
        exact_words(words,list(range(lo,lo+4096,4)))
        data['wide'].append(x|{'words':len(words),'unique_words':len(set(words)),'row_stride':256})
    # Independent physical pairing of original two-step FFN and fused FFN.
    pending={}
    for x in data['sfu']:
        if x['opcode']==53:
            assert x['dst']==x['src0'] and x['dst'] not in pending
            pending[x['dst']]=x
        if x['opcode']==54 and x['src0'] in pending:
            g=pending.pop(x['src0'])
            assert g['done']<=x['launch'] and g['length']==x['length']
            data['ffn'].append(dict(layer=x['layer'],cc=x['src0'],q=x['dst'],length=x['length'],
                first=g['launch'],last=x['done'],gap=x['launch']-g['done'],busy=g['busy']+x['busy'],
                read_B=g['read_B']+x['read_B'],write_B=g['write_B']+x['write_B'],mode='pair'))
        if x['opcode']==60:
            data['ffn'].append(dict(layer=x['layer'],cc=x['src0'],q=x['dst'],length=x['length'],
                first=x['launch'],last=x['done'],gap=0,busy=x['busy'],read_B=x['read_B'],write_B=x['write_B'],mode='fused'))
    assert not pending
    ffn_audit(data['ffn']);assert len(data['ffn'])==64
    policy=items(log,'R5_POLICY')
    effective=policy[0]['effective'] if policy else 0
    if effective in (1,2,3,5,6):assert len(wide)==8
    else:assert not wide
    # Each target residual producer/consumer address is matched by actual launch.
    res=[x for x in spans if x['op']==52]
    rn=items(log,'R5_RESIDUAL')
    shifts={x['tick']:x['shift'] for x in items(log,'R5_DUT_LAUNCH')}
    assert len(rn)==(8 if effective in (3,4,5,6) else 0)
    for j,(rr,x) in enumerate(zip(rn,res[-8:])):
        assert (rr['x'],rr['c'],rr['dst'])==(x['a'],x['b'],x['c'])
        reads=read_words(gg,x['t'],x['end']);writes=word_addresses(gg,x['t'],x['end'],0,2**32)
        residual_audit(x,reads,writes,rr['shift'],shifts.get(x['t']))
        if effective in (3,5,6):
            producer=wide[j];assert producer['c']==x['b'] and producer['end']<=x['t']
        if effective in (4,5,6):
            ln=[y for y in spans if y['op']==56 and x['end']<y['t']][:16]
            next_ln_audit(x,ln)
            for row in ln:
                rwords=read_words(gg,row['t'],row['end'])
                exact_words([addr for addr in rwords if row['a']<=addr<row['a']+256],
                            list(range(row['a'],row['a']+256,4)))
        if effective==6 and j:
            assert x['a']==res[-8+j-1]['c'] and x['c']==res[-8+j-1]['a']
        data['resident_edges'].append(rr|{'task':x['tid'],'launch':x['t'],'done':x['end'],'actual_shift':shifts.get(x['t']),'read_words':len(reads),'write_words':len(writes)})
    # Explicit ownership scopes, including all original GEMMs and newly wide calls.
    for name in ('gemm_optimized','nma_r5_projection','nma_r5_ln','nma_r5_wide'):
        for u,w,x,y,k,stack in calls[name]:
            if a<=u<w<=z:
                data['operator_windows'].append(dict(name=name,start=u,end=w,cycles=w-u,arg0=x,arg1=y,arg2=k,
                    layer=next((v for t,v in reversed(calls['layer']) if t<=u),0)))
    # Separate logical edges using actual producer/consumer addresses and
    # scope timing. Never classify a reused address without its live interval.
    projs=calls['nma_r5_projection']
    if projs:
        assert len(projs)==8
        for i,(u,w,m,n,k,stack) in enumerate(projs):
            rr=[x for x in spans if x['op']==52 and u<=x['t']<=w]
            assert len(rr)==1
            rx=rr[0]
            mm=[x for x in mat if u<=x['t']<=w]
            assert mm and sum(x['m']*x['n']*x['k']*4 for x in mm)==m*n*k
            matrix_done=max(x['end'] for x in mm)
            lncall=next((x for x in calls['nma_r5_ln'] if x[0]>=w),None)
            assert lncall
            lu,lz=lncall[:2]
            rowcmd=[x for x in spans if x['op']==56 and lu<=x['t']<lz]
            assert len(rowcmd)==16
            data['projection_windows'].append(dict(index=i,layer=i//2+1,kind='Wo' if i%2==0 else 'Wdown',
                start=u,end=w,cycles=w-u,m=m,n=n,k=k,matrix_commands=len(mm),residual_start=rx['t'],residual_done=rx['end'],
                ln_start=lu,ln_end=lz,ln_cycles=lz-lu))
            eligible=[]
            for tr in data['traffic']:
                if not isinstance(tr.get('start'),int):continue
                ts,te,addr,sz=tr['start'],tr['end'],tr['addr'],tr['bytes']
                rd=tr['direction']=='nma_rt_read_from_spad'
                if u<=ts<te<=w:
                    if rd and te<=rx['t'] and any(y['end']<=ts and y['c']<=addr<y['c']+4*y['m']*y['n'] for y in mm):role='projection_read'
                    elif not rd and matrix_done<=ts<te<=rx['t'] and addr==rx['a'] and sz==4096:role='skip_stage'
                    elif not rd and matrix_done<=ts<te<=rx['t'] and addr==rx['b'] and sz==4096:role='projection_stage'
                    elif rd and rx['end']<=ts and addr==rx['c'] and sz==4096:role='residual_read'
                    else:continue
                elif lu<=ts<te<=lz and not rd and any(te<=y['t'] and addr<=y['a']<addr+sz for y in rowcmd):role='ln_input_stage'
                else:continue
                eligible.append(tr|dict(edge=role,index=i,layer=i//2+1,kind='Wo' if i%2==0 else 'Wdown',cycles=te-ts))
            data['edges'].extend(eligible)
    if projs:
        lu,lz=calls['nma_r5_ln'][0][:2]
        first_rows=[x for x in spans if x['op']==56 and lu<=x['t']<lz]
        for tr in data['traffic']:
            if not isinstance(tr.get('start'),int):continue
            ts,te,addr,sz=tr['start'],tr['end'],tr['addr'],tr['bytes']
            if lu<=ts<te<=lz and tr['direction']=='nma_rt_stage_to_spad' and any(te<=x['t'] and addr<=x['a']<addr+sz for x in first_rows):
                data['edges'].append(tr|dict(edge='initial_hidden_stage',index=-1,layer=0,kind='initial',cycles=te-ts))
    if effective==6:
        assert [x['readback'] for x in rn]==[0,1]*4
    for u,w,rows,dim,ff,stack in calls['nma_r5_begin']:
        for tr in data['traffic']:
            if isinstance(tr.get('start'),int) and u<=tr['start']<tr['end']<=w:
                data['edges'].append(tr|dict(edge='initial_hidden_stage',index=-1,layer=0,kind='initial',cycles=tr['end']-tr['start']))
    b.update(r5=meta['r5'],variant=meta['variant'],build=meta['base'],seed=meta['seed'],case=meta['case'],
             fuse=meta['fuse'],external_only=meta['external_only'],effective=effective,
             wide_count=len(wide),internal_tiles=sum(x['internal_tiles'] for x in data['matrix_shapes']),
             ffn_busy=sum(x['busy'] for x in data['ffn']),ffn_gap=sum(x['gap'] for x in data['ffn']),
             pair_count=sum(x['mode']=='pair' for x in data['ffn']),fused_count=sum(x['mode']=='fused' for x in data['ffn']))
    return data
def collect(out):
    cache=out/'derived_r5_v2';cache.mkdir(exist_ok=True)
    checks=[];models=[];errors=[]
    for f in sorted((out/'runs_r5').glob('*/try*/result.json')):
        meta=json.loads(f.read_text());checks.append({k:v for k,v in meta.items() if k not in ('argv','env')}|{'attempt':f.parent.name})
        if not meta['ok'] or meta['gate'] not in ('phase10','phase21_budget'):continue
        log=(f.parent/'stdout.log').read_text()
        models.append({k:v for k,v in meta.items() if k not in ('argv','env')}|one(log,'PHASE10_BASELINE')|one(log,'PHASE10_RUNTIME')|one(log,'SW_VAL_MATRIX_TELEMETRY'))
        if meta['build']!='probe':continue
        dest=cache/(meta['key']+'.json')
        if dest.exists():continue
        try:
            d=reduce(f); dest.write_text(json.dumps(d)); print('AUDIT',meta['key'],d['runs'][0]['total_cycles'],flush=True)
        except Exception as exc:
            import traceback;traceback.print_exc();errors.append(meta['key']);print('AUDIT_FAIL',meta['key'],repr(exc),flush=True)
    write(out/'checks.csv',checks);write(out/'all_model_runs.csv',models)
    tables=defaultdict(list)
    for f in sorted(cache.glob('*.json')):
        for name,rr in json.loads(f.read_text()).items():tables[name].extend(dict(run=f.stem,**r) for r in rr)
    for name,rr in tables.items():write(out/(name+'.csv'),rr)
    if errors:raise SystemExit('Audit failed: '+','.join(errors))
if __name__=='__main__':collect(Path(sys.argv[1]))
