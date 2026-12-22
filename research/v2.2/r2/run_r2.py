"""One PIN, separate builds and processes, explicit seed and retry directories."""
from pathlib import Path
import sys,os,subprocess,json,re,time,hashlib,threading
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
kit=Path(__file__).resolve().parent
sys.path.insert(0,str(kit.parent))
import run_r1 as r1
root=r1.root
runner=r1.runner
seed=20261218
variants=['B0','B1','B2','B3','B4','B2b']
decorate0=r1.decorate
def decorate(src):
    body=decorate0(src)
    # Hash read-only Host operands in zero simulation time. The same group can
    # reuse an address from a different layer, never use a pointer as a key alone.
    if 'nma_status_t nma_ln_rows(' in src:
        needle='    const unsigned v = ln_variant;'
        body=body.replace(needle,'''    uint64_t gh=0,bh=0;
    for (uint32_t k=0; k<len; k++) {
        gh=gh*65599u+(uint32_t)g[k];
        if (b) bh=bh*65599u+(uint32_t)b[k];
    }
    printf("[R2_GROUP] rows=%u len=%u eps=%d gamma=%llu beta=%llu gh=%llu bh=%llu has_beta=%d cursor=%u limit=%u count=%u generation=%u\\n",
        rows,len,eps,(unsigned long long)(uintptr_t)g,(unsigned long long)(uintptr_t)b,
        (unsigned long long)gh,(unsigned long long)bh,b!=NULL,rt->spad.cursor,rt->spad.limit,rt->spad.count,rt->dev->generation);
'''+needle)
        body=body.replace('    uint32_t sx, sg, sb = 0, sy;', '''    printf("[R2_PREFLIGHT] block=%u count=%u\\n",block,a->count);
    uint32_t sx, sg, sb = 0, sy;''')
    return body

def build(out,name):
    if (out/name).exists(): raise FileExistsError(out/name)
    if name=='probe':
        r1.functions['nma_ln_rows']='rows,len,(uintptr_t)g'
        r1.decorate=decorate
        r1.build(out)
    else:
        runner.compile_sim(out/name,False,'asic_product',True)
    argv=json.loads((out/name/'compile_command.json').read_text())
    assert str(out/name/'simv_sw_val') in argv and all('worktree-v2.' not in a for a in argv)
    assert all(Path(a).is_relative_to(out) for a in argv if a.endswith('.c'))
    print('BUILT',name,flush=True)

def task(v,c,gate='phase10',s=seed,b='probe'):
    return f'{b}_{variants[v]}_{gate}_{c}_{s}'
def split(key):
    m=re.fullmatch(r'(probe|clean)_(B\d+b?)_(.*)_(\d+)_(\d+)',key)
    b,v,g,c,s=m.groups()
    return b,variants.index(v),g,int(c),int(s)
def readlog(p):return (p/'stdout.log').read_text()
def cycles(p):
    return int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',readlog(p))[1])
def passed(out,key):
    found=[p.parent for p in (out/'runs'/key).glob('try*/result.json') if json.loads(p.read_text())['ok']]
    assert len(found)<=1,key
    return found[0] if found else None

def execute(out,key):
    if passed(out,key):return True
    b,v,g,c,s=split(key)
    folder=out/'runs'/key
    folder.mkdir(parents=True,exist_ok=True)
    attempts=list(folder.glob('try*'))
    p=folder/f'try{len(attempts)+1:02}'
    p.mkdir()
    log=p/'run.log'
    cmd=[str(out/b/'simv_sw_val'),'-no_save','+UVM_TESTNAME=nma_sw_validation_test',
         f'+SW_TEST={g}',f'+SW_SEED={s}',f'+SW_CASE={c}',f'+ntb_random_seed={s}','-l',str(log)]
    info=dict(key=key,argv=cmd,variant=v,cwd=str(p),retry=len(attempts),time=time.time())
    (p/'command.json').write_text(json.dumps(info))
    with (p/'stdout.log').open('w') as f:
        proc=subprocess.run(cmd,env=dict(os.environ,NMA_R2=str(v)),cwd=p,stdout=f,stderr=subprocess.STDOUT)
    txt=readlog(p)
    ok=proc.returncode==0 and '[SW_VAL_PASS]' in txt and '** Report counts by severity' in txt
    ok=ok and all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',txt)==['0'] for k in ('WARNING','ERROR','FATAL'))
    ok=ok and f'[R2_POLICY] variant={v}' in txt and '[SW_VAL_CHECKER_SUMMARY]' in txt
    if g=='r2_ln':
        ok=ok and '[R2_DIRECTED_PASS]' in txt and txt.count('[R2_DOT]')==6
    else:
        ok=ok and txt.count('[PHASE10_LAYER_PASS]')==4 and '[PHASE10_BASELINE]' in txt
    info.update(ok=bool(ok),rc=proc.returncode,elapsed=time.time()-info['time'])
    (p/'result.json').write_text(json.dumps(info))
    print(key,'PASS' if ok else 'FAIL',proc.returncode,flush=True)
    return ok

def run(out,stop=''):
    stages={}
    def group(name,keys):
        stages[name]=list(dict.fromkeys(keys))
        (out/'expected.json').write_text(json.dumps(stages,indent=2))
        todo=[k for k in stages[name] if not passed(out,k)]
        retries=[k for k in todo if (out/'runs'/k).exists()]
        for key in retries:
            assert execute(out,key),key
        with ThreadPoolExecutor(int(os.getenv('R2_JOBS','2'))) as pool:
            result=list(pool.map(lambda key:execute(out,key),[k for k in todo if k not in retries]))
        print(name,'unique',len(stages[name]),'fail',result.count(False),'completed',sum(len(v) for v in stages.values()),flush=True)
        assert all(result),name
        if stop==name:sys.exit(0)
    group('directed',[task(v,0,'r2_ln') for v in [2,4,0,1,5,3]])
    group('baseline',[task(0,i) for i in (506,507)])
    for i in (506,507):
        orig=out/'original'/f'phase10_case{i}'
        same=passed(out,task(0,i))
        assert r1.summary(orig/'stdout.log')==r1.summary(same/'stdout.log')
        assert cycles(same)=={506:1083312,507:1067677}[i]
    for v in [1,2,5,3,4]: group(variants[v],[task(v,i) for i in (506,507)])
    wins=sorted(set(min(range(6),key=lambda v:cycles(passed(out,task(v,i)))) for i in (506,507)))
    (out/'winners.json').write_text(json.dumps(wins))
    core=sorted(set([0,1,2]+wins))
    group('guard',[task(v,i) for v in core for i in (526,527)])
    group('clean',[task(v,i,b='clean') for v in wins for i in (506,507)])
    for v in wins:
        for i in [506,507]:
            assert r1.summary(passed(out,task(v,i))/'stdout.log')==r1.summary(passed(out,task(v,i,b='clean'))/'stdout.log')
    group('seeds',[task(v,i,s=s) for s in [seed+1,seed+2] for v in core for i in (506,507)])
    group('budget',[task(v,i,'phase21_budget') for v in sorted(set([0,2]+wins)) for i in [4,5,6,7,10,11]])
    group('fault',[task(v,i,'r2_ln') for v in (2,4) for i in (1,2,3)])
if __name__=='__main__':
    out=Path(sys.argv[1]).resolve()
    if sys.argv[2]=='run':run(out,*sys.argv[3:])
    else:build(out,sys.argv[2])
