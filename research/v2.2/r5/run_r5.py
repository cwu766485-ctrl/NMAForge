from pathlib import Path
import sys,subprocess,os,re,json,time
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'r3'))
import run_r3 as r3
from run_r3 import r1,runner,r2
root=r3.root
kit=Path(__file__).resolve().parent

def run(out,variant,c,seed=20261218,gate='phase10',build='probe',external_only=False,base='A',fuse=False,r5=0):
    mode='EXT' if external_only else 'COMBO'
    key=f'R5{r5}_{base}{"F" if fuse else ""}_{variant}_{mode}_{build}_{gate}_{c}_{seed}'
    folder=out/'runs_r5'/key;folder.mkdir(parents=True,exist_ok=True)
    if any(json.loads(p.read_text())['ok'] for p in folder.glob('try*/result.json')):return True
    p=folder/f'try{len(list(folder.glob("try*")))+1:02}';p.mkdir()
    if base=='R3':binary=out/('combo_recovery_'+build)/build/'simv_sw_val'
    else:binary=out/(base+'_'+build)/build/'simv_sw_val'
    env={k:v for k,v in os.environ.items() if k not in ('NMA_R3_REUSE','NMA_R3_EXT','NMA_R4_FUSE','NMA_R5')}
    env.update(NMA_R2='4',NMA_R3='9' if external_only else '7',NMA_R4=str(variant))
    env.update(NMA_R5=str(r5))
    if fuse:env.update(NMA_R4_FUSE='1')
    if not external_only:env.update(NMA_R3_REUSE='1',NMA_R3_EXT='1')
    cmd=[str(binary),'-no_save','+UVM_TESTNAME=nma_sw_validation_test',f'+SW_TEST={gate}',f'+SW_CASE={c}',f'+SW_SEED={seed}',f'+ntb_random_seed={seed}','-l',str(p/'run.log')]
    if build=='probe':cmd.append('+R5_TRACE')
    info=dict(r5=r5,key=key,variant=variant,case=c,seed=seed,gate=gate,build=build,base=base,external_only=external_only,fuse=fuse,argv=cmd,env={k:v for k,v in env.items() if k.startswith('NMA_R')})
    (p/'command.json').write_text(json.dumps(info))
    started=time.time()
    with (p/'stdout.log').open('w') as f:proc=subprocess.run(cmd,cwd=p,env=env,stdout=f,stderr=subprocess.STDOUT)
    log=(p/'stdout.log').read_text()
    ok=proc.returncode==0 and '[SW_VAL_PASS]' in log and '[SW_VAL_CHECKER_SUMMARY]' in log and all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',log)==['0'] for k in ['WARNING','ERROR','FATAL'])
    ok=ok and (log.count('[PHASE10_LAYER_PASS]')==4 if gate in ('phase10','phase21_budget') else (('[V21_BOUNDARY_PASS]' in log or '[V21_RECOVERY_PASS]' in log) if gate=='phase21_gemm' else '[R4_DIRECT_PASS]' in log))
    if base!='R3':ok=ok and f'[R4_POLICY] variant={variant}' in log
    info.update(ok=bool(ok),rc=proc.returncode,elapsed=time.time()-started)
    (p/'result.json').write_text(json.dumps(info))
    print(key,'PASS' if ok else 'FAIL',flush=True);return ok

def stage(out,specs):
    with (out/'expected_r5.jsonl').open('a') as f:
        for x in specs:f.write(json.dumps(x)+'\n')
    with ThreadPoolExecutor(2) as p:return list(p.map(lambda x:run(out,*x),specs))
def build(out,kind,base='A',defines=()):
    dst=out/(base+'_'+kind);dst.mkdir(exist_ok=False)
    from unittest.mock import patch
    original=subprocess.run
    def launch(cmd,**kwargs):
        cmd=list(cmd)
        if defines and str(cmd[0]).endswith('/vcs'):
            cmd[1:1]=list(defines)
            (dst/kind/'compile_command.json').write_text(json.dumps(cmd,indent=2))
        return original(cmd,**kwargs)
    with patch.object(subprocess,'run',launch):
        if kind=='probe':
            r1.functions.update(nma_ln_rows='rows,len,(uintptr_t)g',nma_ln_rows_requant_i8='rows,len,(uintptr_t)g',nma_r3_head='seq,dh,causal',nma_r3_softmax='rows,cols,causal')
            r1.functions.update(nma_r5_projection="m,n,k",nma_r5_wide="k,c,(uintptr_t)b",nma_r5_ln="rows,len,s->valid",nma_r5_residual_spad="x,c,dst",nma_r5_begin="rows,dim,ff",nma_r5_end="s->mode,s->mark,s->end")
            r1.decorate=r3.decorate
            r1.build(dst)
        else:runner.compile_sim(dst/kind,False,'asic_product',True)
def base(out):
    for b in ('probe','clean'):
        assert all(stage(out,[(0,c,20261218,'phase10',b,False,'R3') for c in (506,507)]))
    for c in [506,507]:
        paths=[next((out/'runs_r5'/f'R3_0_COMBO_{b}_phase10_{c}_20261218').glob('try*/stdout.log')) for b in ['probe','clean']]
        assert r1.summary(paths[0])==r1.summary(paths[1])
        assert int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',paths[0].read_text())[1])=={506:738139,507:724799}[c]
if __name__=='__main__':
    out=Path(sys.argv[1])
    if sys.argv[2]=='base':base(out)
    elif sys.argv[2]=='build':build(out,sys.argv[3],sys.argv[4] if len(sys.argv)>4 else 'A')
    else:
        v=int(sys.argv[2]);c=int(sys.argv[3]);assert run(out,v,c)
