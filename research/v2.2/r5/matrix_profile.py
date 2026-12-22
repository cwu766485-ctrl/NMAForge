from pathlib import Path
from collections import Counter,deque
import csv,json,os
from audit_r5 import trace,word_addresses,write,exact_words
o=Path(os.environ['OUT']);rows=[];wide=[]
names=['k_words','a_cache_hits','tile_forward_hits','outstanding_highwater','prefetch_completed','prefetch_overlap','prefetch_wait','response_wait','arbiter_stall','writeback_wait','fifo_full','state9']
for f in sorted((o/'runs_r5').glob('*/try*/result.json')):
    m=json.loads(f.read_text())
    if not m['ok'] or m['build']!='probe' or m['gate'] not in ('phase10','phase21_budget','r5_wide'):continue
    p=f.parent/'probe.trace';q=deque()
    for l in p.open():
        x=l.split()
        if x[1:2]==['L'] and int(x[3]) in (48,49):q.append(tuple(map(int,(x[0],*x[2:]))))
        elif x[1:2]==['H']:
            assert q
            a,task,op,ms,ns,k,length,flags,sa,sb,bias,dst=q.popleft()
            t,*vals=map(int,(x[0],*x[2:]))
            assert k==vals[0]
            rows.append(dict(run=m['key'],launch=a,done=t,task=task,op=op,m=ms,n=ns,k=k*4,flags=flags,dst=dst,
                   logical_mac=ms*ns*k*4,tile_shape_count=((ms+15)//16)*((ns+15)//16),**dict(zip(names,vals,strict=True))))
    assert not q
    if m['r5'] in (1,2,3,5,6) or m['gate']=='r5_wide':
        mats=[x for x in rows if x['run']==m['key'] and x['n']==64 and x['m']==16]
        if not mats:continue
        ll,dd,grants=trace(p)
        for x in mats:
            ds=x['dst'];words=word_addresses(grants,x['launch'],x['done'],0,2**32)
            exact_words(words,list(range(ds,ds+4096,4)))
            cols=[(addr-ds)%256//64 for addr in words];hist=Counter(cols)
            assert hist==Counter({i:256 for i in range(4)})
            order=[j for i,j in enumerate(cols) if i==0 or cols[i-1]!=j]
            wide.append(x|{f'tile_col_{i}_words':hist[i] for i in range(4)}|{'tile_col_write_order':str(order)})
write(o/'matrix_profile.csv',rows);write(o/'matrix_wide_internal.csv',wide)
print('Matrix completions',len(rows),'wide',len(wide))
