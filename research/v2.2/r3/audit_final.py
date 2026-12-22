import json,re,csv,sys
from pathlib import Path
from collections import Counter
from run_r3 import names,r1
from analyze import write
def main(out):
    expected=set()
    def key(v,c,s=20261218,g='phase10',b='probe'):return f'{b}_{names[v]}_{g}_{c}_{s}'
    for line in (out/'expected_r3.jsonl').read_text().splitlines():expected.add(key(*json.loads(line)))
    for b,v,c,s,g in json.loads((out/'expected_combo.json').read_text()):expected.add(key(v,c,s,g,b))
    final=json.loads((out/'winner.json').read_text())
    if (out/'expected_final_winner.json').exists():
        for spec in json.loads((out/'expected_final_winner.json').read_text()):expected.add(key(*spec))
        for c in (506,507):expected.add(key(final,c,b='clean'))
    attempts=[]
    found=set()
    for f in sorted((out/'r3_runs').glob('*/*/result.json')):
        r=json.loads(f.read_text());log=(f.parent/'stdout.log').read_text()
        attempts.append(dict(run=r['key'],attempt=f.parent.name,rc=r['rc'],ok=r['ok']))
        if not r['ok']:continue
        assert r['key'] not in found and r['rc']==0
        assert all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',log)==['0'] for k in ['WARNING','ERROR','FATAL'])
        assert '[SW_VAL_PASS]' in log and '[SW_VAL_CHECKER_SUMMARY]' in log
        assert '[R3_POLICY]' in log
        found.add(r['key'])
    assert found==expected,(expected-found,found-expected)
    # Every successful full probe must independently reduce into the ledger.
    models={x for x in found if x.startswith('probe_') and '_r3_sm_' not in x}
    assert models=={p.stem for p in (out/'r3_derived').glob('*.json')}
    for c in (506,507):
        samples={v:json.loads((out/'r3_derived'/(key(v,c)+'.json')).read_text()) for v in range(12)}
        for v in range(12):
            r=samples[v]['runs'][0]
            assert r['sfu_unclassified']==r['old_c_B']==0
            assert r['matrix_launches']==(192 if c==506 else 181)
            assert r['ln_rows']==144 and r['sm_rows']==256
            if v not in (7,10,11):assert r['retired']==(825 if c==506 else 807)
            else:assert r['retired']==(585 if c==506 else 567) and r['macro_children']==256
        sa,sb=samples[2],samples[3]
        for x,y in zip(sa['queue'],sb['queue'],strict=True):
            for field in ('op','task','length','src0','src1','bias','dst','flags','m','n','k_words'):assert x[field]==y[field],field
        for x,y in zip(sa['traffic'],sb['traffic'],strict=True):
            for field in ['direction','addr','bytes']:assert x.get(field)==y.get(field)
        for v,w,delta in [(2,3,0),(3,4,16384),(4,5,16384),(5,8,4096)]:
            for d in ('dma_read_bytes','dma_write_bytes'):
                assert samples[v]['runs'][0][d]-samples[w]['runs'][0][d]==delta,(v,w,d)
        assert min(range(12),key=lambda v:samples[v]['runs'][0]['total_cycles'])==final
        for v in [0,9,final]:
            for b in ['probe','clean']:
                assert key(v,c,b=b) in found
            logs=[next((out/'r3_runs'/key(v,c,b=b)).glob('try*/stdout.log')) for b in ['probe','clean']]
            assert r1.summary(logs[0])==r1.summary(logs[1])
        for v in [10,11]:
            log=next((out/'r3_runs'/key(v,c)).glob('try*/stdout.log')).read_text()
            assert Counter(re.findall(r'\[R3_MACRO_LIST_USE\].*? reused=(\d)',log))=={'0':4,'1':12}
    # Three representative head timelines for main variants.
    examples=[]
    for c in (506,507):
        for v in [0,3,final]:
            run=key(v,c);data=json.loads((out/'r3_derived'/(run+'.json')).read_text())
            for h in [0,7,15]:
                for x in data['heads']:
                    if x['head']==h:examples.append(dict(run=run,kind='head',**x))
                for x in data['sfu']:
                    if x['head']==h:examples.append(dict(run=run,kind='sfu',**x))
                for x in data.get('macro_children',[]):
                    if x['head']==h:examples.append(dict(run=run,kind='child',**x))
    write(out/'representative_heads.csv',examples)
    directed=[]
    for f in (out/'r3_runs').glob('probe_*_r3_sm_*/*/result.json'):
        r=json.loads(f.read_text())
        if not r['ok']:continue
        full=0;wraps=0;last=0;size=0
        for line in (f.parent/'probe.trace').open():
            if ' S ' in line and int(line.split()[2],16)&0x4000:full+=1
            if ' Q ' in line:
                a=line.split();tail=int(a[2]);size=int(a[-1]);wraps+=int(tail<last);last=tail
        directed.append(dict(run=r['key'],queue_size=size,wraps=wraps,cpl_full_state_edges=full))
    assert any(r['queue_size']==5 and r['wraps']>0 and r['cpl_full_state_edges']>0 for r in directed)
    write(out/'directed.csv',directed)
    faults=[]
    for f in (out/'fault_runs').glob('*/*/result.json'):
        r=json.loads(f.read_text());log=(f.parent/'stdout.log').read_text()
        x=dict(run=f.parent.parent.name,attempt=f.parent.name,build=Path(r['argv'][0]).parents[1].name,ok=r['ok'],rc=r['rc'])
        if r['case']<3:
            m=re.search(r'\[R3_ABORT_EDGE\] row=(\d+) phase=(\d+) writes=(\d+)',log)
            assert m and r['ok']
            x.update(row=int(m[1]),phase=int(m[2]),writes=int(m[3]),guard_prefix='[R3_ABORT_GUARD_PREFIX_PASS]' in log)
        faults.append(x)
    assert len(faults)==10 and all(f['ok'] for f in faults)
    write(out/'faults.csv',faults)
    write(out/'attempts.csv',attempts)
    summary=dict(expected=len(expected),attempts=len(attempts),unique_pass=len(found),full_probe=len(models),
                 faults=len(faults),s0_restore=4,failed_attempts=sum(not r['ok'] for r in attempts),blocked=0)
    (out/'audit_summary.json').write_text(json.dumps(summary,indent=2))
    print(summary)
if __name__=='__main__':main(Path(sys.argv[1]))
