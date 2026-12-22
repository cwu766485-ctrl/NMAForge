from pathlib import Path
from collections import defaultdict,Counter
import os,csv,json
import numpy as np
from audit_r5 import trace,word_addresses,write,o
out=Path(os.environ['OUT']);b=out/'r4_input'
def historical_path(path):
    p=Path(path)
    if p.is_file():
        relative=Path(*p.parts[-3:])
    else:
        relative=Path(*p.parts[-2:])
        if p.suffix in ('.json','.log','.trace'):
            relative=Path(*p.parts[-3:])
    local=Path(os.environ.get('R5_R4_RAW',str(out/'r4_raw')))/relative
    return local if local.exists() else p

def rows(n):return list(csv.DictReader((b/(n+'.csv')).open()))
runrows={r['run']:r for r in rows('runs')}
attempts=rows('all_attempts');sfus=rows('sfu');ffn=rows('ffn');gemms=rows('gemms');traffic=rows('traffic')
result=[];masks=[]
for case in (506,507):
 for prefix in ('D','HF'):
    key=f'{prefix}_6_COMBO_probe_phase10_{case}_20261218'
    r=runrows[key];start,end=int(r['start']),int(r['end'])
    p=historical_path(next(x['path'] for x in attempts if x['run']==key))
    ll,dd,gg=trace(p/'probe.trace')
    ee=defaultdict(list)
    with (p/'probe.trace').open() as f:
        for line in f:
            v=line.split()
            if v[0]=='config':continue
            t=int(v[0])
            if v[1]=='S':ee['S'].append((t,*map(lambda s:int(s,16),v[2:])))
            elif start<=t<end and v[1] in ('C','T','Q'):ee[v[1]].append((t,*map(int,v[2:])))
    cpl=ee['C'];ret=ee['T'];assert len(cpl)==len(ret)==int(r['retired'])
    ids=[c[1] for c in cpl];cpl_start=dict((c[1],c[0]) for c in cpl)
    retire=dict((c[1],t[0]) for c,t in zip(cpl,ret,strict=True))
    previous_head=0;ci=0;consume={};visible={}
    for t,tailq,head,tail,doorbell,size in ee['Q']:
        n=(head-previous_head)%size
        for tid in ids[ci:ci+n]:consume[tid]=t
        ci+=n;previous_head=head
    assert ci==len(ids),(key,ci,len(ids))
    # During macro handoff processor_cplq_tail temporarily selects the
    # serial CP pointer. Use actual completion writer retirement and the
    # matching published tail rather than counting those mux transitions.
    for i,tid in enumerate(ids):
        expected=(i+1)%65
        visible[tid]=next(q[0] for q in ee['Q'] if retire[tid]<=q[0]<=consume[tid] and q[3]==expected)
    ms,_,_,_,_=o.state_view(ee,start,end)
    for g in (x for x in gemms if x['run']==key and int(x['gelu'])+int(x['fused'])>0):
        a,z=int(g['start']),int(g['end'])
        for mask,count in zip(*np.unique(ms[a-start:z-start]&511,return_counts=True)):
            masks.append(dict(run=key,layer=g['layer'],mask=int(mask),cycles=int(count)))
    for i,tile in enumerate(sorted((x for x in ffn if x['run']==key),key=lambda x:int(x['first']))):
        first,last=int(tile['first']),int(tile['last'])
        parts=[x for x in sfus if x['run']==key and first<=int(x['launch'])<=last and int(x['src0'])==int(tile['cc']) and int(x['opcode']) in (53,54,60)]
        assert len(parts)==(2 if prefix=='D' else 1)
        for j,s in enumerate(parts):
            tid=int(s['task']);a,z=int(s['launch']),int(s['done'])
            target=int(s['dst']);length=int(s['length']);bytes=length*(1 if int(s['opcode']) in (54,60) else 4)
            writes=[t for t,client,strobe,addr,read in gg if a<=t<=z and client in (2,3) and not read and target<=addr<target+bytes]
            assert writes and max(writes)<=z<cpl_start[tid]<=retire[tid]<=visible[tid]<=consume[tid]
            result.append(dict(run=key,model=case,tile=i,layer=tile['layer'],op=s['opcode'],task=tid,
                launch=a,first_write=min(writes),last_write=max(writes),done=z,cpl_start=cpl_start[tid],retire=retire[tid],
                visible=visible[tid],consume=consume[tid],busy=s['busy'],port_wait=s['port_wait'],response_gap=s['response_gap']))
        q=int(tile['q'])
        read=next(x for x in sorted(traffic,key=lambda x:int(x['start']) if x['start'].isdigit() else 2**63)
                if x['run']==key and x['direction']=='nma_rt_read_from_spad' and int(x['addr'])==q and int(x['start'])>=last)
        result[-1].update(consumer_start=read['start'],consumer_end=read['end'])
write(out/'r4_tile_lifecycle.csv',result);write(out/'r4_ffn_active_masks.csv',masks)
print('R4 tile lifecycle',len(result))
