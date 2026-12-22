from run_r3 import *
out=Path(sys.argv[1]);kind=sys.argv[2]
def run(v,c,seed=20261218,gate='phase10'):
    name='MACRO_REUSE' if v==10 else 'EXT_MACRO_REUSE'
    key=f'{kind}_{name}_{gate}_{c}_{seed}'
    p=out/'r3_runs'/key
    p.mkdir(parents=True,exist_ok=True)
    for f in p.glob('try*/result.json'):
        if json.loads(f.read_text())['ok']:return
    while int(subprocess.run(['pgrep','-cx','simv_sw_val'],capture_output=True,text=True).stdout.strip() or 0)>=2:time.sleep(1)
    p=p/f'try{len(list(p.glob("try*")))+1:02}';p.mkdir()
    argv=[str(out/('combo_'+kind)/kind/'simv_sw_val'),'-no_save','+UVM_TESTNAME=nma_sw_validation_test',f'+SW_TEST={gate}',f'+SW_CASE={c}',f'+SW_SEED={seed}',f'+ntb_random_seed={seed}','-l',str(p/'run.log')]
    env=dict(os.environ,NMA_R2='4',NMA_R3='7',NMA_R3_REUSE='1')
    if v==11:env['NMA_R3_EXT']='1'
    started=time.time()
    with (p/'stdout.log').open('w') as f:res=subprocess.run(argv,cwd=p,env=env,stdout=f,stderr=subprocess.STDOUT)
    log=(p/'stdout.log').read_text()
    ok=res.returncode==0 and '[SW_VAL_PASS]' in log and log.count('[PHASE10_LAYER_PASS]')==4 and all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',log)==['0'] for k in ['WARNING','ERROR','FATAL'])
    info=dict(key=key,variant=v,argv=argv,R2=4,R3=7,reuse=1,ext=int(v==11),ok=bool(ok),rc=res.returncode,elapsed=time.time()-started)
    (p/'result.json').write_text(json.dumps(info));print(key,'PASS' if ok else 'FAIL',flush=True)
if len(sys.argv)>3:
    args=sys.argv[3:];run(int(args[0]),int(args[1]),int(args[2]) if len(args)>2 else 20261218,args[3] if len(args)>3 else 'phase10')
else:
    for v in (10,11):
        for c in (506,507):run(v,c)
