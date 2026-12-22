from verify import *
import zipfile,csv,tempfile
from collect import collect
from report import report

def produce(out,source,r1):
    collect(out)
    report(out)
    verify(out,source)
    name='NMAForge_V2.2_R2_Feedback.zip'
    bundle=Path(tempfile.mkdtemp(prefix='delivery_',dir=out))
    def put(f,rel=None):
        t=bundle/(rel or f.name)
        t.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(f,t)
    for file in ('REPORT_CN.md study.patch overlay.diff monitor.diff source.sha256 import.sha256 git_status.txt parser_tests.log history.log '
                 'expected.json winners.json versions.json r1.state run.log host.log host_pin.log').split():put(out/file)
    for f in (out/'minimal').glob('*.txt'):put(f,'minimal/'+f.name)
    for f in out.glob('*.csv*'):put(f)
    shutil.copytree(kit.parent,bundle/'research/v2.2',ignore=shutil.ignore_patterns('__pycache__'))
    for f in ['replay.sh','REPRODUCE.md']:
        put(kit/f)
        shutil.copyfile(kit/f,out/f)
    for f in ['cases.csv','attempts.json','checks.csv']:put(r1/f,'history/'+f)
    commands=[]
    for f in sorted((out/'runs').glob('*/*/command.json')):
        item=json.loads(f.read_text())
        item.update(NMA_R2=str(item['variant']))
        commands.append(item)
    (bundle/'commands').mkdir()
    (bundle/'commands/runs.json').write_text(json.dumps(commands,indent=2))
    for b in ['original','probe','clean']:
        put(out/b/'compile_command.json','commands/'+b+'.json')
        put(out/(b+'.warnings'),'commands/'+b+'.warnings')
    put(out/'original/results.json','commands/original_results.json')
    put(out/'original/cases.json','commands/original_cases.json')
    put(out/'overlay/sw_validation.f','commands/overlay.f')
    def tab(n):return list(csv.DictReader((out/(n+'.csv')).open()))
    checks=tab('checks')
    keys=[r['run'] for r in checks]
    assert len(set(keys))==len(keys)
    plans=json.loads((out/'expected.json').read_text())
    expected=['original_506','original_507']+sum(plans.values(),[])
    assert sorted(keys)==sorted(expected)
    attempts=tab('attempts')
    manifest=dict(pin=pin,root=str(root),out=str(out),R1=sha(r1/'NMAForge_V2.2_R1_Feedback.zip'),
        compile_cwd=str(runner.SIM_DIR),jobs=2,simulation='VCS/DPI, asic_product, long-task',
        binaries={n:sha(out/n/'simv_sw_val') for n in ['original','probe','clean']},
        trace_hash={str(f.relative_to(out)):sha(f) for glob in ['runs/*/*/probe.trace','runs/*/*/stdout.log','original/phase*/stdout.log'] for f in sorted(out.glob(glob))},
        expected=expected,unique=len(keys),attempted=len(attempts)+2,passed=keys,failed=[],blocked=[],
        failed_attempts=tab('failures'),retries=[r for r in attempts if r['retry']=='True'],
        models=len(tab('runs')),stages={k:len(v) for k,v in plans.items()},
        original_reference='commands/original_cases.json',protected=['rtl','sw/golden','dv/uvm','dv/system/sw_validation/checkers'],
        checks='clean git archive PIN + git apply --check + apply + source.sha256 + make test + Valgrind; protected diff and untracked paths empty')
    (out/'manifest.json').write_text(json.dumps(manifest,indent=2))
    put(out/'manifest.json')
    (bundle/'contents.sha256').write_text(''.join(f'{sha(f)}  {f.relative_to(bundle)}\n' for f in sorted(bundle.rglob('*')) if f.is_file()))
    zip_path=out/name
    with zipfile.ZipFile(zip_path,'x',compression=zipfile.ZIP_DEFLATED,compresslevel=7) as z:
        for f in sorted(bundle.rglob('*')):
            if f.is_file():z.write(f,f.relative_to(bundle))
    test=Path(tempfile.mkdtemp(prefix='extract_',dir=out))
    with zipfile.ZipFile(zip_path) as z:
        assert not z.testzip()
        z.extractall(test)
    subprocess.run(['sha256sum','--check','--quiet','contents.sha256'],cwd=test,check=True)
    subprocess.run(['bash','-n','replay.sh'],cwd=test,check=True)
    (out/(name+'.sha256')).write_text(sha(zip_path)+'  '+name+'\n')
    print('PASS',len(keys),'blocked 0 failed 0 retries',len(manifest['retries']))
    print('WT',root,'OUT',out,'ZIP',zip_path,sha(zip_path))
    for row in tab('runs'):
        if row['case'] in ['506','507'] and row['seed']==str(seed):print(row['variant'],row['model'],row['total_cycles'])
if __name__=='__main__':produce(*map(Path,sys.argv[1:]))
