"""Collect a bounded local feedback bundle. Only explicitly selected inputs are exported."""
from pathlib import Path
import hashlib,sys,os,gzip,shutil,subprocess,json,re,zipfile,platform
from run_r1 import root,kit,runner,seed,pairs,groups,summary
from compare import write
from analyze import checked_log,model_check,rows
PIN='b6b5ec8276981c627ea4b1c92346a111a5e0d245'
OLD='797b0efa6f57afaf4895e69c1cd990b69d0c669e'
def sha(path):
    with path.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()

def shell(*args):
    return subprocess.check_output(args,cwd=root,text=True).strip()

def git(*args): return shell('git',*args)

def sources(out):
    files={kit/f.name for f in kit.iterdir() if f.is_file()}
    files.update([Path(runner.__file__),runner.SIM_DIR/'sw_validation.f'])
    for base in ['sw/include','sw/hal/dpi','dv/system/sw_validation/tests/c','dv/system/sw_validation/dpi']:
        files.update((root/base).rglob('*.h'))
    files.update((root/'research/v2.1/tools').glob('*.py'))
    files.update((root/'research/v2.1/evidence').glob('round[34]/*.csv'))
    info={}
    for name in ('clean','probe'):
        p=out/name
        cmd=json.loads((p/'compile_command.json').read_text())
        parsed=set()
        for s in re.findall(r"Parsing (?:design|included) file '([^']+)'",(p/'compile.log').read_text()):
            path=(runner.SIM_DIR/s).resolve()
            if path.is_relative_to(root) or path.is_relative_to(out/'overlay'):
                assert path.is_file(),path
                parsed.add(path)
        assert root/'rtl/top/ai_accel_top.v' in parsed
        parsed.update(Path(s) for s in cmd if s.endswith(('.c','.f')))
        assert (out/'overlay/tb_nma_sw_validation.sv' if name=='probe' else runner.SIM_DIR.parent/'env/tb_nma_sw_validation.sv') in parsed
        files.update(parsed)
        warnings=[s for s in (out/(name+'.log')).read_text().splitlines() if re.search(r'warning:|Warning-\[',s,re.I)]
        info[name]=dict(command=cmd,simv_sha256=sha(p/'simv_sw_val'),input_count=len(parsed),
            input_files=sorted(str(x) for x in parsed),warnings=warnings)
    assert info['clean']['warnings']==info['probe']['warnings']
    files.update(root/s for s in git('ls-files','sw','dv/system/sw_validation').splitlines() if s.endswith(('.c','.h','.sv','.svh')))
    with (out/'source.sha256').open('w') as f:
        for p in sorted(files):
            if p.is_file(): print(sha(p),'',p,file=f)
    return info

def audit_git():
    assert git('rev-parse','HEAD')==PIN
    assert sha(root/'sw/operators/nma_ops_matrix.c')=='450c63e980a13d935d877e86794155e9572b7df6e53214a382a36dcfd48539e7'
    git('diff','--exit-code','HEAD','--')
    git('diff','--check')
    sources=git('ls-files','--others','--exclude-standard').splitlines()
    assert all(f.startswith('research/v2.2/') for f in sources)
    data=dict(pin=PIN,branch=git('branch','--show-current'),worktree=str(root),
        rtl=git('rev-parse',PIN+':rtl'),old=OLD,added=sources,product_diff='empty')
    if subprocess.run(['git','cat-file','-e',OLD+'^{commit}'],stderr=subprocess.DEVNULL).returncode==0:
        git('diff','--exit-code',OLD,PIN,'--','rtl')
        data['old_tree']=git('rev-parse',OLD+':rtl')
        assert data['old_tree']==data['rtl']
    prior=root.parent/'worktree-v2.1'
    if prior.is_dir():
        data['v21_head']=git('-C',str(prior),'rev-parse','HEAD')
        data['v21_status']=git('-C',str(prior),'status','--porcelain')
    return data

def evidence(out,partial=False):
    minimal=out/'minimal'
    minimal.mkdir(exist_ok=True)
    raw=out/'raw_gz'
    raw.mkdir(exist_ok=True)
    index=[]
    cmds=[]
    checks=[]
    clean=json.loads((out/'clean/results.json').read_text())
    assert len(clean)==2
    for build,cases in [('clean',pairs),('probe',sum(groups,[]))]:
        for gate,cid in cases:
            name=f'{gate}_case{cid}'
            folder=out/build/name
            log=folder/'stdout.log'
            if partial and not (folder/'result.json').exists() and build=='probe': continue
            r=next(x for x in clean if x[:2]==[gate,cid]) if build=='clean' else json.loads((folder/'result.json').read_text())
            assert r[2] and r[:2]==[gate,cid]
            txt=checked_log(log)
            run=build+'_'+name
            if build=='clean': model_check(txt,cid%10//2,'TinyGPT2')
            args=[str(out/build/'simv_sw_val'),'-no_save','+UVM_TESTNAME=nma_sw_validation_test',
                  f'+SW_TEST={gate}',f'+SW_SEED={seed}',f'+SW_CASE={cid}',f'+ntb_random_seed={seed}','-l',str(folder/'run.log')]
            cmds.append(dict(run=run,cwd=str(folder),argv=args))
            selected=[s for s in txt.splitlines() if re.search(r'\[(?:PHASE10_\w+|PHASE11_OBS|V21_\w+|SW_VAL_PASS|SW_VAL_CHECKER_SUMMARY|SW_VAL_MATRIX_TELEMETRY|CLUSTER_TASK_LIFECYCLE|DMA_PREDICTOR_SUMMARY|AXI_LEDGER_SUMMARY|DESC_PREDICTOR_SUMMARY)\] |^UVM_(WARNING|ERROR|FATAL)\s*:',s)]
            (minimal/(run+'.log')).write_text('\n'.join(selected)+'\n')
            item=dict(run=run,build=build,gate=gate,case_id=cid,seed=seed,stdout=str(log),sha256=sha(log))
            if build=='probe':
                trace=folder/'probe.trace'
                item.update(trace=str(trace),trace_sha256=sha(trace))
                for path in [log,trace]:
                    target=raw/(run+'.'+path.name+'.gz')
                    if not target.exists():
                        with gzip.open(target,'wb',compresslevel=3) as z,path.open('rb') as f: shutil.copyfileobj(f,z)
                    with gzip.open(target) as z: assert hashlib.file_digest(z,'sha256').hexdigest()==sha(path)
            index.append(item)
            checks.append(dict(run=name,build=build,runner='PASS',returncode=0,SW_VAL_PASS=1,severity='0/0/0',
                audit='PASS' if not partial else 'pending',**r[5]))
    if partial: return
    assert len(index)==37 and len(rows(out/'cases.csv'))==35
    write(out,'log_index',index)
    write(out,'checks',checks)
    (out/'commands.json').write_text(json.dumps(cmds,indent=2))
    diff={}
    for entry in clean:
        gate,cid=entry[:2]
        name=f'{gate}_case{cid}'
        other=json.loads((out/'probe'/name/'result.json').read_text())
        assert other[5]==entry[5]
        base,probe=[summary(out/k/name/'stdout.log') for k in ('clean','probe')]
        assert base==probe and all(base.values())
        diff[cid]=dict(differences=[],compared=base,runner_fields=len(entry[5]))
    (out/'clean_probe.json').write_text(json.dumps(diff,indent=2))

def package(out):
    import numpy,matplotlib
    manifest=audit_git()
    if (out/'attempts.json').exists():
        manifest['attempts']=json.loads((out/'attempts.json').read_text())
        for attempt in manifest['attempts']['interrupted']:
            trace=out/attempt['directory']/'probe.trace'
            attempt.update(trace_sha256=sha(trace),status='interrupted before result')
        initial=Path('/home/ray/workspace/NMAForge')
        if initial.is_dir():
            manifest['external_worktree_at_end']=dict(head=git('-C',str(initial),'rev-parse','HEAD'),
                branch=git('-C',str(initial),'branch','--show-current'),
                status=git('-C',str(initial),'status','--short'))
    evidence(out)
    builds=sources(out)
    manifest.update(output=str(out),compile_cwd=str(runner.SIM_DIR),python=sys.version,
        numpy=numpy.__version__,matplotlib=matplotlib.__version__,gcc=shell('gcc','--version').splitlines()[0],
        vcs=next(t.strip() for t in (out/'clean.log').read_text().splitlines() if 'Version V-' in t),
        uvm='1.2',host=platform.system()+' '+platform.machine(),profile='asic_product',long_task=True,seed=seed,
        jobs=2,compiled=builds,clean=2,probe=35,failed=0,blocked=0,top='tb_ai_accel_uvm',
        config=rows(out/'cases.csv')[0]['config'],license='two builds and runs succeeded',files='source.sha256')
    (out/'manifest.json').write_text(json.dumps(manifest,indent=2))
    (out/'changes.txt').write_text('\n'.join(manifest['added'])+'\nTracked product diff empty. See overlay.diff for OUT-only instrumentation.\n')
    path=out/'NMAForge_V2.2_R1_Feedback.zip'
    evidence_files=list(out.glob('*.csv'))+list((out/'minimal').glob('*.log'))
    evidence_files +=[out/s for s in 'REPORT_CN.md REPRODUCE.md manifest.json changes.txt commands.json source.sha256 clean_probe.json history.log tests.log overlay.diff descriptor_timeline.csv.gz host.png dut.png'.split()]
    with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=7) as z:
        for file in sorted(evidence_files): z.write(file,file.relative_to(out))
        for file in sorted(kit.iterdir()):
            if file.is_file(): z.write(file,file.relative_to(root))
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None and len(z.namelist())==len(set(z.namelist()))
        assert not any('simv' in f or 'csrc' in f for f in z.namelist())
        print('ZIP integrity PASS',len(z.namelist()),'files')
    line=sha(path)+'  '+path.name
    Path(str(path)+'.sha256').write_text(line+'\n')
    print(line)
if __name__=='__main__':
    dst=Path(sys.argv[1]).resolve()
    if len(sys.argv)>2:
        print(audit_git()['rtl'])
        print({k:v['input_count'] for k,v in sources(dst).items()})
        evidence(dst,True)
    else: package(dst)
