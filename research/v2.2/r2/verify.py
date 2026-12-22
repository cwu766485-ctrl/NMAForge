"""Reconstruct sources from the archived patch and validate the actual compile paths."""
from run_r2 import *
import shutil,platform,difflib
pin='b6b5ec8276981c627ea4b1c92346a111a5e0d245'
def git(*args,cwd=root):return subprocess.check_output(['git',*args],cwd=cwd,text=True)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def verify(out,source):
    assert git('rev-parse','HEAD').strip()==pin and git('branch','--show-current').strip()==''
    assert git('status','--short','--branch','--untracked-files=all',cwd=source)==(out/'r1.state').read_text()
    assert git('rev-parse','HEAD',cwd=source).strip()==pin
    git('diff','--check')
    paths=['rtl','sw/golden','dv/uvm','dv/system/sw_validation/checkers']
    assert not git('diff','--exit-code',pin,'--',*paths)
    assert not git('ls-files','--others','--',*paths)
    changes=git('diff','--name-only',pin).splitlines()
    assert set(changes)==set(('sw/include/nma_operators.h sw/models/nma_model_tiny_gpt2.c sw/models/nma_model_tiny_vit.c '
        'sw/operators/nma_ops_sfu.c dv/system/sw_validation/dpi/nma_sw_dpi_bridge.c dv/system/sw_validation/tests/c/sw_val_phase6_models.c').split())
    (out/'study.patch').write_text(git('diff','--binary',pin))
    (out/'git_status.txt').write_text(git('status','--short','--branch','--untracked-files=all'))
    diff=[]
    for line in (out/'import.sha256').read_text().splitlines():
        digest,name=line.split()
        assert sha(source/name)==digest
        diff+=list(difflib.unified_diff((source/name).read_text().splitlines(True),(root/name).read_text().splitlines(True),'R1/'+name,'R2/'+name))
    (out/'monitor.diff').write_text(''.join(diff))
    assert (kit.parent/'probe.svh').read_text()==(source/'research/v2.2/probe.svh').read_text()+(kit/'probe_extra.svh').read_text()
    versions=dict(Python=platform.python_version(),VCS='V-2023.12-SP1_Full64',uvm='1.2')
    for tool in ('gcc','valgrind','git'):
        versions[tool]=subprocess.check_output([tool,'--version'],text=True).splitlines()[0]
    import numpy
    versions['numpy']=numpy.__version__
    (out/'versions.json').write_text(json.dumps(versions,indent=2))
    canonical=[]
    sources=set(changes)
    for directory in ['rtl','sw','dv','research/v2.1/tools']:
        for file in git('ls-files',directory).splitlines():
            if Path(file).suffix in {'.v','.sv','.svh','.vh','.py','.c','.h','.f'} or Path(file).name=='Makefile':
                sources.add(file)
    sources.update(str(f.relative_to(root)) for f in kit.parent.rglob('*') if f.is_file() and '__pycache__' not in f.parts)
    for build in ['original','probe','clean']:
        argv=json.loads((out/build/'compile_command.json').read_text())
        assert argv[argv.index('-top')+1]=='tb_ai_accel_uvm'
        assert argv[argv.index('-ntb_opts')+1]=='uvm-1.2'
        assert all(x in argv for x in ['+define+VCS','+define+AI_ENABLE_CNM=0','+define+AI_ENABLE_MATRIX_B_CACHE=0',
            '+define+AI_DMA_MAX_BURST_BEATS=32','+define+AI_SPAD_WORDS_PER_BANK=32768'])
        assert str(out/build/'simv_sw_val') in argv
        assert not any('/worktree-v' in x for x in argv)
        fl=(runner.SIM_DIR/argv[argv.index('-f')+1]).resolve()
        assert fl==(out/'overlay/sw_validation.f' if build=='probe' else runner.SIM_DIR/'sw_validation.f')
        for inc in re.findall(r'-I(\S+)',argv[argv.index('-CFLAGS')+1]):assert Path(inc).is_relative_to(root) and Path(inc).exists()
        cfiles=[Path(x) for x in argv if x.endswith('.c')]
        assert all((x.is_relative_to(root) or (build=='probe' and x.parent==out/'overlay')) and x.is_file() for x in cfiles)
        canonical.append([x.name for x in cfiles])
        log=(out/(build+'.log')).read_text()
        warn=[x for x in log.splitlines() if re.search('warning:|Warning-\\[|Error-\\[',x)]
        assert len(warn)==2 and all('cc1plus' in x and '-std=c11' in x for x in warn)
        (out/(build+'.warnings')).write_text('\n'.join(warn)+'\n')
    assert canonical[0]==canonical[1]==canonical[2]
    (out/'source.sha256').write_text(''.join(f'{sha(root/f)}  {f}\n' for f in sorted(sources)))
    import tempfile
    test=Path(tempfile.mkdtemp(prefix='rebuild_',dir=out))
    wt=test/'worktree'
    wt.mkdir()
    tar=subprocess.Popen(['git','archive',pin],cwd=root,stdout=subprocess.PIPE)
    subprocess.run(['tar','-xf','-'],cwd=wt,stdin=tar.stdout,check=True)
    assert tar.wait()==0
    git('apply','--check',str(out/'study.patch'),cwd=wt)
    git('apply',str(out/'study.patch'),cwd=wt)
    shutil.copytree(kit.parent,wt/'research/v2.2',ignore=shutil.ignore_patterns('__pycache__'))
    assert all(sha(wt/f)==sha(root/f) for f in sources)
    with (test/'host.log').open('w') as f:
        subprocess.run(['bash','research/v2.2/r2/host.sh',str(test)],cwd=wt,stdout=f,stderr=subprocess.STDOUT,check=True)
    print('PASS git apply, clean archive rebuild Host+Valgrind, protected files, compile paths, R1 state',test,len(sources))
if __name__=='__main__':verify(Path(sys.argv[1]),Path(sys.argv[2]))
