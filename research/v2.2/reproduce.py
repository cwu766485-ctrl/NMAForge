"""Fresh run entry. Use a local licensed VCS/UVM environment and an empty OUT."""
import sys,os,subprocess
from pathlib import Path
from run_r1 import kit,root,runner,pairs,seed
from archive import audit_git
def main():
    assert __debug__, 'Python assertions must be enabled'
    out=Path(sys.argv[1]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    if any(out.iterdir()) or out.is_relative_to(root): raise ValueError('choose a fresh empty OUT outside worktree')
    os.chdir(root)
    audit_git()
    os.environ.update(MPLBACKEND='Agg',MPLCONFIGDIR=str(out/'mpl'),PYTHONDONTWRITEBYTECODE='1')
    def run(script,*args,log=None):
        cmd=[sys.executable,'-B','-u',str(script),*map(str,args)]
        print(cmd,flush=True)
        if log:
            with (out/log).open('w') as f:
                subprocess.run(cmd,check=True,stdout=f,stderr=subprocess.STDOUT)
        else: subprocess.run(cmd,check=True)
    run(kit/'audit_history.py',log='history.log')
    run(kit/'history_logs.py',out)
    run(kit/'map_signals.py',out)
    run(kit/'test_parser.py',log='tests.log')
    run(runner.__file__,'--profile','asic_product','--long-task','--jobs','2','--out',out/'clean',
        '--cases',*[f'{g}:{i}:{seed}' for g,i in pairs],log='clean.log')
    run(kit/'run_r1.py',out,log='probe.log')
    for script in ['analyze','compare','detail','report','archive']: run(kit/(script+'.py'),out)
if __name__=='__main__': main()
