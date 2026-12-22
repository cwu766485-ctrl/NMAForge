from run_r5 import *
o=Path(os.environ['OUT'])
def samples(v):
    results=[]
    for c in (506,507):
        f=next((o/'runs_r5'/f'R5{v}_R5F_6_COMBO_probe_phase10_{c}_20261218').glob('try*/result.json'))
        assert json.loads(f.read_text())['ok']
        results.append(int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',(f.parent/'stdout.log').read_text())[1]))
    return results
ranking={v:samples(v) for v in range(7)}
winner=min(ranking,key=lambda v:sum(ranking[v]))
(o/'winner.json').write_text(json.dumps(dict(ranking=ranking,winner=winner),indent=2))
print('WINNER',winner,ranking,flush=True)
def spec(c,v=winner,f=True,seed=20261218,gate='phase10',kind='probe',ext=False,base='R5V3'):
    return (6,c,seed,gate,kind,ext,base,f,v)
# Re-run exact module-level equations/old regressions without concurrent sim jobs.
module=o/'module_replay'
with (module/'stdout.log').open('w') as log:
    rc=subprocess.run([str(module/'simv'),'-no_save',f'+VECTORS={o}/module_vectors/vectors.txt','-l',str(module/'run.log')],cwd=module,stdout=log,stderr=subprocess.STDOUT).returncode
assert rc==0 and 'FUSION_PASS cases=1792' in (module/'stdout.log').read_text()
# Final source bridge and winner pair on identical RTL/simulator, clean and probe.
stage(o,[spec(c,v,f,kind=k) for k in ('probe','clean') for v,f in ((0,True),(winner,False),(winner,True)) for c in (506,507)])
stage(o,[spec(c,winner,True,kind="clean",base="R5off") for c in (506,507)])
# Faults run before long sensitivity and warm workloads.
stage(o,[spec(c,6,True,gate='r5_fault') for c in range(5)])
stage(o,[spec(c,0,True,gate='r4_fusion') for c in range(9)])
stage(o,[spec(0,0,False,gate='r4_fusion',base='Hoff')])
stage(o,[spec(c,0,True,gate='r4_chain_fault') for c in (0,1)])
stage(o,[spec(0,0,True,gate='r4_cpl_full')])
stage(o,[spec(c,0,True,gate='r4_cache_life') for c in (0,1)])
stage(o,[spec(8,0,False,gate='phase21_gemm')])
# Fair same-seed controls, on and off, with original Guard and budget settings.
for seed in (20261219,20261220):
    stage(o,[spec(c,v,f,seed=seed) for v,f in ((0,True),(winner,False),(winner,True)) for c in (506,507)])
stage(o,[spec(c,v,f) for v,f in ((0,True),(winner,False),(winner,True)) for c in (526,527)])
for c in (4,5,6,7,10,11):
    ext=c>=6
    stage(o,[spec(c,v,f,gate='phase21_budget',ext=ext) for v,f in ((0,True),(winner,False),(winner,True))])
# H1 and strongest R5 cold/warm sessions with exact R4-C configuration.
for v in (0,winner):
    stage(o,[spec(c,v,True,gate='r5_weight_model',kind='clean',base='R5S') for c in range(6,12)])
    stage(o,[spec(c,v,True,gate='r5_weight_model',kind='clean',base='R5S') for c in range(6)])
# Changed weight contents at same address with resident hidden state.
stage(o,[spec(c,winner,True,gate='r5_weight_model',kind='clean',base='R5S') for c in (13,14,16,17)])
print('FOLLOW FINISHED',flush=True)
