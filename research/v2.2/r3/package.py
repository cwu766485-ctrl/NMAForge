from pathlib import Path
import sys,os,hashlib,json,subprocess,shutil,tempfile,zipfile,difflib,platform
from run_r3 import root,runner
from analyze import collect
sys.path.insert(0,str(Path(__file__).parent))
from report import main
from decision import main as decide
from audit_final import main as audit
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def cmd(args,cwd=root):return subprocess.check_output(args,cwd=cwd,text=True)
def pack(out):
    collect(out);audit(out);main(out);decide(out)
    pin='b6b5ec8276981c627ea4b1c92346a111a5e0d245'
    protected=['rtl','sw/golden','dv/uvm','dv/system/sw_validation/checkers']
    assert not cmd(['git','diff','--exit-code',pin,'--',*protected])
    assert not cmd(['git','ls-files','--others','--',*protected])
    assert not cmd(['git','diff','--check'])
    assert cmd(['git','rev-parse','HEAD']).strip()==pin
    r1tree=Path('/home/ray/nmaforge-v2.0/worktree-v2.2')
    r2tree=Path('/home/ray/nmaforge-v2.0/runs/v22_r2_nwle0FbT/worktree')
    for name,tree in [('r1.state',r1tree),('r2.state',r2tree)]:
        assert cmd(['git','status','--short','--branch','--untracked-files=all'],cwd=tree)==(out/name).read_text()
    patch=[]
    for f in sorted((out/'b4_sources').rglob('*')):
        if f.is_file():
            rel=f.relative_to(out/'b4_sources')
            patch.extend(difflib.unified_diff(f.read_text().splitlines(True),(root/rel).read_text().splitlines(True),f'a/{rel}',f'b/{rel}'))
    (out/'r3a.patch').write_text(''.join(patch))
    source=set(f.split(maxsplit=1)[1] for f in (out/'r2_input/source.sha256').read_text().splitlines())
    source.update(str(f.relative_to(root)) for f in (root/'research/v2.2/r3').rglob('*') if f.is_file() and '__pycache__' not in f.parts)
    (out/'source.sha256').write_text(''.join(f'{sha(root/f)}  {f}\n' for f in sorted(source)))
    test=Path(tempfile.mkdtemp(prefix='rebuild_',dir=out))
    fresh=test/'worktree';fresh.mkdir()
    p=subprocess.Popen(['git','archive',pin],cwd=root,stdout=subprocess.PIPE)
    subprocess.run(['tar','-xf','-'],cwd=fresh,stdin=p.stdout,check=True)
    assert p.wait()==0
    for name in [out/'r2_input/study.patch',out/'r3a.patch']:
        subprocess.run(['git','apply','--check',str(name)],cwd=fresh,check=True)
        subprocess.run(['git','apply',str(name)],cwd=fresh,check=True)
        if name.name=='study.patch':
            shutil.copytree(out/'r2_input/research/v2.2',fresh/'research/v2.2',ignore=shutil.ignore_patterns('__pycache__'))
            subprocess.run(['sha256sum','-c',str(out/'r2_input/source.sha256')],cwd=fresh,stdout=subprocess.DEVNULL,check=True)
    shutil.copytree(root/'research/v2.2/r3',fresh/'research/v2.2/r3',ignore=shutil.ignore_patterns('__pycache__'))
    assert all(sha(root/f)==sha(fresh/f) for f in source)
    with (test/'host.log').open('w') as f:
        subprocess.run(['make','-C','sw','test','BUILD_DIR=../../host_r3'],cwd=fresh,stdout=f,stderr=subprocess.STDOUT,check=True)
        subprocess.run(['python3','research/v2.2/r3/test_audit.py'],cwd=fresh,stdout=f,stderr=subprocess.STDOUT,check=True)
        subprocess.run(['gcc','-std=c11','-g','-O1','-Wall','-Wextra','-Werror','-Iinclude','-Ihal/mock','../research/v2.2/r3/host_r3.c',
            'driver/nma_driver.c','golden/nma_golden.c','hal/mock/nma_hal_mock.c',*[str(x.relative_to(fresh/'sw')) for x in (fresh/'sw/runtime').glob('*.c')],'operators/nma_ops_sfu.c','operators/nma_ops_matrix.c','-o',str(test/'host_r3/softmax_test')],cwd=fresh/'sw',stdout=f,stderr=subprocess.STDOUT,check=True)
        subprocess.run(['valgrind','--error-exitcode=41','--leak-check=full',str(test/'host_r3/softmax_test')],cwd=fresh/'sw',stdout=f,stderr=subprocess.STDOUT,check=True)
    bundle=Path(tempfile.mkdtemp(prefix='delivery_',dir=out))
    def copy(p,rel=None):
        dst=bundle/(rel or p.name);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,dst)
    for name in ['preflight.py','preflight.log','r2_source_check.log','REPORT_CN.md','REPRODUCE.md','RTL_DECISION.md','ROW_COMMAND_SPEC.md','source.sha256','r3a.patch','expected_r3.jsonl','winner.json','r3_run.log','r3_audit.log','parser_tests.log','host_new.log','host_new2.log','host_extreme.log','host_r3.log','expected_combo.json','expected_final_winner.json','initial_winner.json','combo_run.log','final_winner.log','final_audit.log','audit_final_result.log','recovery_main.log','recovery_fault_retry.log','reuse_fault_build.log','audit_summary.json','environment.txt','parser_tests2.log','s0_run.log','fault2.log','r1.state','r2.state']:
        copy(out/name)
    copy(Path('/home/ray/nmaforge-v2.0/runs/v22_r2_nwle0FbT/NMAForge_V2.2_R2_Feedback.zip'),'R2_Feedback.zip')
    copy(root/'research/v2.2/r3/replay.sh','replay.sh')
    copy(test/'host.log','rebuild_host.log')
    shutil.copytree(root/'research/v2.2/r3',bundle/'research/v2.2/r3',ignore=shutil.ignore_patterns('__pycache__'))
    for f in out.glob('*.csv'):copy(f)
    for f in (out/'minimal_r3').glob('*.txt'):copy(f,'minimal/'+f.name)
    commands=[]
    for loc in ('runs','r3_runs','fault_runs','recovery_runs'):
        for f in sorted((out/loc).glob('*/*/result.json')):
            commands.append(dict(path=str(f.relative_to(out)),**json.loads(f.read_text())))
    (bundle/'commands').mkdir()
    (bundle/'commands/runs.json').write_text(json.dumps(commands,indent=2))
    for b in ['probe','clean','study_probe/probe','study_clean/clean','fault_build/sim','fault_build2/sim','combo_probe/probe','combo_recovery_probe/probe','combo_recovery_clean/clean','reuse_fault2/sim','reuse_fault3/sim']+(['combo_clean/clean'] if (out/'combo_clean/clean/compile_command.json').exists() else []):
        dirpath=out/b
        argv=json.loads((dirpath/'compile_command.json').read_text())
        assert str(dirpath/'simv_sw_val') in argv and argv[argv.index('-top')+1]=='tb_ai_accel_uvm'
        assert all(Path(x).is_relative_to(out) for x in argv if x.endswith('.c'))
        copy(dirpath/'compile_command.json','commands/'+b.replace('/','_')+'.json')
        copy(dirpath/'compile.log','commands/'+b.replace('/','_')+'.log')
    for d in (out/'overlay',out/'study_probe/overlay',out/'fault_build/overlay',out/'fault_build2/overlay',out/'combo_probe/sources',out/'combo_clean/sources',out/'combo_recovery_probe/sources',out/'combo_recovery_clean/sources',out/'reuse_fault2/sources',out/'reuse_fault3/sources'):
        if not d.exists():continue
        for f in d.iterdir():
            if f.suffix in ('.c','.sv','.f'):copy(f,'overlays/'+str(d.relative_to(out))+'/'+f.name)
    for s in ['overlay.diff','study_probe/overlay.diff']:
        copy(out/s,'overlays/'+s)
    manifest=dict(pin=pin,worktree=str(root),out=str(out),R2_sha=sha(bundle/'R2_Feedback.zip'),winner=json.loads((out/'winner.json').read_text()),
        attempts=len(commands),passed=sum(x['ok'] for x in commands),failed=sum(not x['ok'] for x in commands),blocked=0,
        tools={'vcs':'V-2023.12-SP1','uvm':'1.2','python':platform.python_version(),'gcc':cmd(['gcc','--version']).splitlines()[0]},
        git_status=cmd(['git','status','--short','--branch','--untracked-files=all']),
        trace_sha256={str(p.relative_to(out)):sha(p) for pattern in ['runs/*/*/probe.trace','r3_runs/*/*/probe.trace','fault_runs/*/*/stdout.log','recovery_runs/*/*/stdout.log','recovery_runs/*/*/probe.trace'] for p in sorted(out.glob(pattern))})
    (out/'manifest.json').write_text(json.dumps(manifest,indent=2))
    copy(out/'manifest.json')
    (bundle/'contents.sha256').write_text(''.join(f'{sha(f)}  {f.relative_to(bundle)}\n' for f in sorted(bundle.rglob('*')) if f.is_file()))
    target=out/'NMAForge_V2.2_R3_Feedback.zip'
    with zipfile.ZipFile(target,'x',zipfile.ZIP_DEFLATED,compresslevel=7) as z:
        for f in sorted(bundle.rglob('*')):
            if f.is_file():z.write(f,f.relative_to(bundle))
    extract=Path(tempfile.mkdtemp(prefix='extract_',dir=out))
    with zipfile.ZipFile(target) as z:
        assert z.testzip() is None and len(z.namelist())==len(set(z.namelist()))
        z.extractall(extract)
    subprocess.run(['sha256sum','--check','--quiet','contents.sha256'],cwd=extract,check=True)
    subprocess.run(['bash','-n','replay.sh'],cwd=extract,check=True)
    (out/(target.name+'.sha256')).write_text(f'{sha(target)}  {target.name}\n')
    print(target,sha(target),manifest['attempts'],manifest['passed'],manifest['failed'])
if __name__=='__main__':pack(Path(sys.argv[1]))
