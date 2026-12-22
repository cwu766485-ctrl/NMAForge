"""Independent compact pass: identify the winner of each denied LN request."""
from collections import Counter
def contention(path,rows):
    grants={}
    denied={}
    with path.open() as f:
        for line in f:
            if ' P ' in line:
                t,_,value,*_=line.split()
                x=int(value,16)
                if x&4 and not x&512:
                    grants[int(t)]=['desc','cpl','core','line','banked','dma','dma_line'][(x>>7).bit_length()-1]
            elif ' operand ' in line:
                t,_,segment,ready,addr=line.split()
                if ready=='0':denied[int(t)]=int(segment)
    counts=Counter()
    for r in rows:
        for t in range(r['launch'],r['done']+1):
            if t in denied:
                counts[(['X','gamma','beta'][denied.pop(t)],grants[t])]+=1
    assert not denied and sum(counts.values())==sum(r['port_wait'] for r in rows)
    return [dict(segment=k[0],winner=k[1],denied=n) for k,n in sorted(counts.items())] or [dict(segment='none',winner='none',denied=0)]
