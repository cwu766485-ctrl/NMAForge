#!/usr/bin/env python3
"""Prepare a V1.11 research snapshot and optionally run matched VCS full models.
Run with a local Git clone. New files in OUTPUT only. Requires git and GNU tar.
"""
import argparse, hashlib, json, os, subprocess, sys
from pathlib import Path
from run_host import variant, repl

SHA='797b0efa6f57afaf4895e69c1cd990b69d0c669e'
CHOICES={'base':(16,0),'exact':(16,0),'roll':(16,1),'k32':(32,0),'k64':(64,0),
         'k256':(256,0),'roll_k64':(64,1),'roll_k256':(256,1)}
def generate(raw,name):
    if name=='base':return raw
    cap,rolling=CHOICES[name]
    return repl(variant(raw),'extern unsigned int kcap, rolling;',
                f'const unsigned int kcap = {cap}u, rolling = {rolling}u;')
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('repo',type=Path)
    p.add_argument('output',type=Path,help='Fresh destination outside the source Git repository')
    p.add_argument('candidate',choices=list(CHOICES))
    p.add_argument('--seeds',choices=('focus','all'),default='focus')
    p.add_argument('--jobs',type=int,default=2)
    p.add_argument('--run',action='store_true',help='Actually invoke the VCS runner and collector')
    a=p.parse_args();dest=a.output.resolve()
    if a.jobs<1:p.error('jobs must be positive')
    repo=Path(subprocess.check_output(['git','-C',a.repo,'rev-parse','--show-toplevel'],text=True).strip()).resolve()
    if repo==dest or repo in dest.parents or dest.exists():p.error('use a fresh output folder outside the repo')
    subprocess.run(['git','-C',repo,'cat-file','-e',SHA+'^{commit}'],check=True)
    if a.run:
        vcs=Path(os.getenv('VCS_HOME','/opt/Synopsys/vcs/V-2023.12-SP1'))/'bin/vcs'
        if not vcs.is_file():p.error('VCS not found. Set VCS_HOME or omit --run to stage only.')
    dest.mkdir(parents=True,exist_ok=False)
    tree=dest/'snapshot';tree.mkdir()
    with subprocess.Popen(['git','-C',repo,'archive','--format=tar',SHA],stdout=subprocess.PIPE) as archive:
        subprocess.run(['tar','-xf','-','-C',tree],stdin=archive.stdout,check=True)
        if archive.wait()!=0:raise RuntimeError('Git archive failed')
    matrix=tree/'sw/operators/nma_ops_matrix.c'
    if matrix.is_symlink() or tree not in matrix.resolve().parents:raise ValueError('Unsafe source path')
    old=matrix.read_text()
    new=generate(old,a.candidate)
    if old!=new:matrix.write_text(new)
    cases=[f'phase10:{i}:{20261218+i//10}' for i in range(30 if a.seeds=='all' else 10) if i%10 in (6,7,8,9)]
    cmd=[sys.executable,'dv/system/sw_validation/scripts/run_sw_regress.py','--profile','asic_product',
         '--long-task','--jobs',str(a.jobs),'--out',str(dest/'vcs'),'--cases',*cases]
    post=[sys.executable,'sw/tools/collect_runtime_ablation.py','--run','asic_product:'+str(dest/'vcs'),
          '--baseline','docs/benchmark/V1_11_PERFORMANCE_BASELINE.csv','--out',str(dest/'tables')]
    record=dict(sha=SHA,variant=a.candidate,domain='NOT_RUN',cases=cases,cmd=cmd,collector=post,
                matrix_sha256=hashlib.sha256(new.encode()).hexdigest())
    def stamp(status):
        record['domain']=status;(dest/'run.json').write_text(json.dumps(record,indent=2)+'\n')
    stamp('NOT_RUN')
    if not a.run:print('Prepared only:',dest);return
    stamp('RUNNING')
    try:
        completed=subprocess.run(cmd,cwd=tree)
        if (dest/'vcs/results.json').exists():subprocess.run(post,cwd=tree,check=True)
        completed.check_returncode()
        if not (dest/'tables/V1_11_RUNTIME_ABLATION.csv').exists():raise RuntimeError('No metrics')
        stamp('RTL_REVIEW_REQUIRED')
    except BaseException:
        stamp('FAILED_OR_INCOMPLETE');raise
if __name__=='__main__':main()
