"""Observe the two real cold/stable warm forward windows of R4-C sessions."""
from pathlib import Path
from collections import Counter,defaultdict,deque
import json,os,sys
import numpy as np
from audit_r5 import o,old,items,write
out=Path(os.environ['OUT'])
src=(Path(__file__).resolve().parents[1]/'observe.py').read_text().replace('assert ident!=0','assert ident>=0')
ns={};exec(compile(src,'warm_external_observer','exec'),ns)
labels=o.labels
def external(name,addr,stack):
    if name=='dpi_ddr_write' and 0x8000<=addr<0x9040:return 'ddr_in','cmd_slot_external'
    return labels(name,addr,stack)
rows=[];ops=[];traffic=[];host_rows=[];layers=[]
for f in sorted((out/'runs_r5').glob('*R5W*/*/result.json')):
    m=json.loads(f.read_text())
    if not m['ok']:continue
    p=f.parent;log=(p/'stdout.log').read_text();calls=o.parse_calls(log)
    cfg,e,ports,grants,losses,bursts=ns['transactions'](p/'probe.trace')
    obs=items(log,'PHASE11_OBS');assert len(obs)==len(calls['start'])==len(calls['stop'])==2
    for n,((a,_),(z,_),perf) in enumerate(zip(calls['start'],calls['stop'],obs,strict=True),1):
        assert z-a==perf['observed_cycles']
        mask,sf,mat,event,stall=o.state_view(e,a,z);act=mask&511
        assert not np.any((mask&3)==3), "Matrix/SFU concurrent grant attribution requires owner tags"
        o.labels=external
        try:host,names,leaves=o.host_view(calls,a,z)
        finally:o.labels=labels
        totals=Counter()
        for k,count in zip(*np.unique(host,return_counts=True)):
            kind,role,caller=names[int(k)]
            if kind.startswith('ddr'):category='command_ddr' if role=='cmd_slot_external' else 'DDR'
            elif kind=='delay':category='delay'
            elif role in ('cmd_slot','cpl_slot','guard','payload'):category=role
            elif role in ('cpl_head','cpl_tail'):category='cpl_control'
            elif kind=='read' and caller in ('nma_wait','nma_wait_all','poll_dma_done'):category='poll'
            else:category='unknown' if kind=='unknown' else 'other_mmio'
            totals['host_'+category]+=int(count)
            host_rows.append(dict(run=m['key'],request=n,kind=kind,role=role,category=category,caller=caller,cycles=int(count)))
        assert sum(x['cycles'] for x in host_rows if x['run']==m['key'] and x['request']==n)==z-a
        rows.append(dict(run=m['key'],r5=m['r5'],case=m['case'],request=n,start=a,end=z,cycles=z-a,
            idle=int(np.count_nonzero(act==0)),matrix=int(np.count_nonzero(mask&1)),sfu=int(np.count_nonzero(mask&2)),
            dma=int(np.count_nonzero(mask&32)),cp=int(np.count_nonzero(mask&64)),
            **perf,**totals))
        launches=[x for x in e['L'] if a<=x[0]<z];finish=defaultdict(deque)
        for tick,bits in e['E']:
            if a<=tick<z:
                for j in range(8):
                    if bits&(1<<j):finish[j].append(tick)
        for tick,tid,op,m1,n1,k,length,flags,sa,sb,bias,dst in launches:
            eng=o.engine(op);done=finish[eng].popleft()
            loc=slice(tick-a,done+1-a)
            g=[x for x in old.cut(grants,tick,done+1) if x[1] in (2,3,4)] if eng in (3,4) else []
            ops.append(dict(run=m['key'],request=n,task=tid,op=op,m=m1,n=n1,k=k*4,length=length,src0=sa,src1=sb,
                dst=dst,launch=tick,done=done,cycles=done-tick,layer=next((l for t,l in reversed(calls['layer']) if a<=t<=tick),0),
                read_B=sum(x[4] for x in g if x[3]),write_B=sum(x[4] for x in g if not x[3]),
                busy=int(np.count_nonzero(mask[loc]&{3:1,4:2,7:32}.get(eng,0))),
                phase_cycles=str(np.bincount(sf[loc][mask[loc]&2!=0]&15,minlength=16).tolist()) if eng==4 else 'N/A'))
        assert not any(finish.values())
        for x in bursts:
            if a<=x['issue']<z:traffic.append(dict(run=m['key'],request=n,**x))
    for x in items(log,'R5_WARM_LAYER'):layers.append(dict(run=m['key'],**x))
for name,data in [('warm_windows',rows),('warm_ops',ops),('warm_axi',traffic),('warm_host',host_rows),('warm_layers',layers)]:write(out/(name+'.csv'),data)
print('Warm trace windows',len(rows),'operator events',len(ops),'AXI bursts',len(traffic))
