from run_r3 import *
out=Path(sys.argv[1])
kind=sys.argv[2]
def do(c):
    base=out/'recovery_runs'/f'{kind}_{c}'
    base.mkdir(parents=True,exist_ok=True)
    p=base/f'try{len(list(base.glob("try*")))+1:02}';p.mkdir()
    if kind=='fault':binary=out/'reuse_fault3/sim/simv_sw_val';gate='r3_list_recover'
    else:binary=out/('combo_recovery_'+kind)/kind/'simv_sw_val';gate='phase10'
    cmd=[str(binary),'-no_save','+UVM_TESTNAME=nma_sw_validation_test',f'+SW_TEST={gate}',f'+SW_CASE={c}','+SW_SEED=20261218','+ntb_random_seed=20261218','-l',str(p/'run.log')]
    env=dict(os.environ,NMA_R2='4',NMA_R3='7',NMA_R3_REUSE='1')
    if kind!='fault':env['NMA_R3_EXT']='1'
    with (p/'stdout.log').open('w') as f:r=subprocess.run(cmd,cwd=p,env=env,stdout=f,stderr=subprocess.STDOUT)
    log=(p/'stdout.log').read_text()
    ok=r.returncode==0 and '[SW_VAL_PASS]' in log and all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',log)==['0'] for k in ['WARNING','ERROR','FATAL'])
    if kind=='fault':ok=ok and '[R3_LIST_RECOVER_PASS]' in log
    else:
        old=next((out/'r3_runs'/f'{kind}_EXT_MACRO_REUSE_phase10_{c}_20261218').glob('try*/stdout.log'))
        ok=ok and r1.summary(old)==r1.summary(p/'stdout.log')
    (p/'result.json').write_text(json.dumps(dict(key=f'{kind}_{c}',argv=cmd,ok=bool(ok),rc=r.returncode)))
    print(kind,c,'PASS' if ok else 'FAIL',flush=True)
    return ok
with ThreadPoolExecutor(2) as pool:
    assert all(pool.map(do,[0] if kind=='fault' else [506,507]))
