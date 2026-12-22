from run_r4 import *
out=Path(os.environ['OUT'])
def m(v,c,gate='phase10',build='probe',ext=False,base='D',seed=20261218,fuse=False):
    return (v,c,seed,gate,build,ext,base,fuse)
def cycles(key):
    for f in (out/'runs_r4'/key).glob('try*/result.json'):
        if json.loads(f.read_text())['ok']:
            s=(f.parent/'stdout.log').read_text()
            return int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',s)[1])
    return None
# A main must finish before next two-simulation batch.
while len(list((out/'runs_r4').glob('A_[0-5]_COMBO_probe_phase10_*/try01/result.json')))<12:
    time.sleep(10)
# Independent cases, preserve any failures and continue.
stage(out,[m(0,c,'r4_weight') for c in range(3)])
stage(out,[m(v,c,'r4_ln') for v in (1,4) for c in (0,1,2,3)])
stage(out,[m(v,2,'phase21_gemm') for v in (6,7)])
stage(out,[m(v,c) for v in (6,7) for c in (506,507)])
results={}
for c in (506,507):
    records=[]
    for v in range(8):
        base='A' if v<6 else 'D'
        t=cycles(f'{base}_{v}_COMBO_probe_phase10_{c}_20261218')
        if t is not None:records.append((t,v,base))
    results[c]=sorted(records)
print('WINNERS',results,flush=True)
(out/'winner_a.json').write_text(json.dumps(results,indent=2))
