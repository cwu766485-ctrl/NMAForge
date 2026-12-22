from pathlib import Path
import sys,os,re,json,time,subprocess
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'r2'))
import run_r2 as r2
from run_r2 import r1,runner
root=r2.root
names=['S0','S1','S2','S3','S4','S5a','S1b','MACRO','S5b','EXT','MACRO_REUSE','EXT_MACRO_REUSE']
def decorate(src):
    body=r2.decorate(src)
    if 'nma_r3_head(rt,qh' in body:
        body=body.replace('            if (nma_r3_strategy()', '            r1_mark("head_start",l,h,0);\n            if (nma_r3_strategy()')
        body=re.sub(r'((?:scatter_head_ctx|vit_scatter_head)\(ctx_h, concat_i8, [^;]+;)',r'\1\n            r1_mark("head_end",l,h,0);',body, count=1)
    return body
def build(out,b):
    out.mkdir(exist_ok=False)
    if b=='probe':
        r1.functions.update(nma_ln_rows='rows,len,(uintptr_t)g',nma_r3_head='seq,dh,causal',nma_r3_softmax='rows,cols,causal')
        r1.decorate=decorate
        r1.build(out)
    else:runner.compile_sim(out/b,False,'asic_product',True)
def run(out,v,c,s=20261218,g='phase10',b='probe'):
    key=f'{b}_{names[v]}_{g}_{c}_{s}'
    folder=out/'r3_runs'/key
    folder.mkdir(parents=True,exist_ok=True)
    for old in folder.glob('try*/result.json'):
        if json.loads(old.read_text())['ok']:return True
    p=folder/f'try{len(list(folder.glob("try*")))+1:02}'
    p.mkdir()
    binary=out/('study_'+b)/b/'simv_sw_val'
    cmd=[str(binary),'-no_save','+UVM_TESTNAME=nma_sw_validation_test',f'+SW_TEST={g}',f'+SW_SEED={s}',f'+SW_CASE={c}',f'+ntb_random_seed={s}','-l',str(p/'run.log')]
    info=dict(key=key,argv=cmd,variant=v,R2=4,R3=v,started=time.time(),cwd=str(p))
    (p/'command.json').write_text(json.dumps(info))
    with (p/'stdout.log').open('w') as f:
        r=subprocess.run(cmd,env=dict(os.environ,NMA_R2='4',NMA_R3=str(v)),cwd=p,stdout=f,stderr=subprocess.STDOUT)
    txt=(p/'stdout.log').read_text()
    ok=r.returncode==0 and '[SW_VAL_PASS]' in txt and '[SW_VAL_CHECKER_SUMMARY]' in txt and all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',txt)==['0'] for k in ['WARNING','ERROR','FATAL'])
    ok=ok and f'[R3_POLICY] variant={v}' in txt and ('[R3_DIRECTED_PASS]' in txt if g=='r3_sm' else txt.count('[PHASE10_LAYER_PASS]')==4)
    info.update(ok=bool(ok),rc=r.returncode,elapsed=time.time()-info['started'])
    (p/'result.json').write_text(json.dumps(info))
    print(key,'PASS' if ok else 'FAIL',r.returncode,flush=True)
    return ok
def stage(out, specs):
    with (out/'expected_r3.jsonl').open('a') as f:
        for spec in specs:f.write(json.dumps(spec)+'\n')
    with ThreadPoolExecutor(2) as pool:
        return list(pool.map(lambda item:run(out,*item),specs))
def cycles(out,v,c):
    p=out/'r3_runs'/f'probe_{names[v]}_phase10_{c}_20261218'
    files=[x.parent/'stdout.log' for x in p.glob('try*/result.json') if json.loads(x.read_text())['ok']]
    return int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',files[0].read_text())[1]) if files else 10**12
def matrix(out):
    for v in [1,6,2,3,4]:
        stage(out,[(v,0,20261218,'r3_sm'),(v,1,20261218,'r3_sm')])
    for v in [0,1,6,2,3,4,5,8,7,9]:
        stage(out,[(v,c) for c in [506,507]])
    winner=min([v for v in range(10) if all(cycles(out,v,c)<10**12 for c in [506,507])],key=lambda v:sum(cycles(out,v,c) for c in [506,507]))
    (out/'winner.json').write_text(json.dumps(winner))
    for v in sorted({0,3,winner}):stage(out,[(v,c) for c in [526,527]])
    for s in (20261219,20261220):
        for v in sorted({0,winner}):stage(out,[(v,c,s) for c in [506,507]])
    for v in sorted({0,winner}):
        stage(out,[(v,c,20261218,'phase21_budget') for c in [4,5,6,7,10,11]])
    for v in sorted({0,winner}):stage(out,[(v,c,20261218,'phase10','clean') for c in [506,507]])
if __name__=='__main__':
    out=Path(sys.argv[1])
    if sys.argv[2]=='build':build(out/('study_'+sys.argv[3]),sys.argv[3])
    elif sys.argv[2]=='run':matrix(out)
    else:run(out,*map(int,sys.argv[2:]))
