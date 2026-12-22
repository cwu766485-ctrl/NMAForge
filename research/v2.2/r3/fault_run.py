from run_r3 import *
out=Path(sys.argv[1])
build=sys.argv[2] if len(sys.argv)>2 else 'fault_build'
for c in range(6 if len(sys.argv)>2 else 4):
    p=out/'fault_runs'/f'case{c}'
    p.mkdir(parents=True,exist_ok=True)
    trydir=p/f'try{len(list(p.glob("try*")))+1:02}'
    trydir.mkdir()
    argv=[str(out/build/'sim/simv_sw_val'),'-no_save','+UVM_TESTNAME=nma_sw_validation_test','+SW_TEST=r3_fault',f'+SW_CASE={c}','+SW_SEED=20261218','+ntb_random_seed=20261218','-l',str(trydir/'run.log')]
    with (trydir/'stdout.log').open('w') as f:
        proc=subprocess.run(argv,cwd=trydir,env=dict(os.environ,NMA_R2='4',NMA_R3='3'),stdout=f,stderr=subprocess.STDOUT)
    log=(trydir/'stdout.log').read_text()
    ok=proc.returncode==0 and '[SW_VAL_PASS]' in log and (('[R3_ACTIVE_ABORT_PASS]' in log and '[R3_ABORT_EDGE]' in log) if c<3 else '[R3_PACK_PASS]' in log if c==3 else '[R3_MACRO_REUSE_PASS]' in log)
    ok=ok and all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',log)==['0'] for k in ['WARNING','ERROR','FATAL'])
    (trydir/'result.json').write_text(json.dumps(dict(case=c,argv=argv,rc=proc.returncode,ok=bool(ok))))
    print(c,'PASS' if ok else 'FAIL',flush=True)
