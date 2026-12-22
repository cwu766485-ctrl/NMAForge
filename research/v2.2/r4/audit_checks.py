"""Independent R4 end-to-end accounting and mutation checks."""
from collections import Counter
def queue_audit(rows,retired,launches,epoch,expected_epoch=1):
    assert epoch==expected_epoch
    c=[x[2] for x in rows if x[1]=='C']
    t=[x for x in rows if x[1]=='T']
    l=[x for x in rows if x[1]=='L']
    assert len(c)==len(t)==retired and len(set(c))==retired
    assert len(l)==launches
def ffn_audit(rows):
    for x in rows:
        n=x['length'];fused=x['mode']=='fused'
        assert n%4==0
        assert x['read_B']==n*(4 if fused else 8)
        assert x['write_B']==n*(1 if fused else 5)
def load_queue(path,start,end):
    with path.open() as f:
        rows=[]
        for line in f:
            parts=line.split()
            if parts[1:2] in (['C'],['T'],['L']) and start<=int(parts[0])<end:
                rows.append((int(parts[0]),parts[1],*map(int,parts[2:])))
    return rows
if __name__=='__main__':
    import sys,json
    from pathlib import Path
    out=Path(sys.argv[1])
    data=json.loads((out/'derived_r4/A_0_COMBO_probe_phase10_506_20261218.json').read_text())
    r=data['runs'][0];q=load_queue(out/'runs_r4/A_0_COMBO_probe_phase10_506_20261218/try01/probe.trace',r['start'],r['end'])
    queue_audit(q,r['retired'],825,1);ffn_audit(data['ffn'])
    def fails(name,fn):
        try:fn()
        except AssertionError:print('MUTATION_REJECTED',name);return
        raise AssertionError('mutation escaped: '+name)
    c=next(x for x in q if x[1]=='C');l=next(x for x in q if x[1]=='L')
    fails('duplicate_completion',lambda:queue_audit(q+[c],r['retired'],825,1))
    fails('missing_launch',lambda:queue_audit([x for x in q if x!=l],r['retired'],825,1))
    fails('wrong_epoch',lambda:queue_audit(q,r['retired'],825,2))
    rows=[x.copy() for x in data['ffn']];rows[0]['write_B']-=4
    fails('dropped_word',lambda:ffn_audit(rows))
    print('R4_AUDIT_MUTATION_PASS')
