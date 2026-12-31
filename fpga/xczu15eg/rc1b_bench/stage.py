"""Prepare isolated native Windows workspaces. Never write inside RC1b."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

here = Path(__file__).resolve().parent
root = Path(os.environ['RC_PACKAGE']).resolve(strict=True)
out = Path(sys.argv[1]).resolve()
if root == out or root in out.parents:
    raise ValueError('Choose a fresh work directory outside the package')
sys.dont_write_bytecode = True
sys.path.insert(0, str(root/'deploy'))
from deploy import digest, preflight, read_verified_manifest

manifest = read_verified_manifest(root)
preflight(root, 'zu15eg_bringup_128k', 131072, 75, manifest)
xsa = root/'hw/cimforge_board.xsa'
if (digest(xsa) != '0b23e4fd6bd2aaf1091832d15a4d2c1dbef913641303e4fa46d223546707e3de'
        or manifest['sw_git_commit'] != '50c5753451d3fbf9b1525e76ab3ae0decd961d0f'
        or digest(root/'models/model_fixture.h') != 'e03a2cbe9a26fa2313ae66071910fd39c3e335241acc65231f86d16866e87a4d'):
    raise ValueError('RC1b benchmark platform or fixture mismatch')

out.mkdir(parents=True)
for mode in ('gemm', 'inference', 'profile'):
    work = out/mode
    src = work/'source'
    for group in ('sw', 'config'):
        shutil.copytree(root/'source'/group, src/group)
    shutil.copyfile(here/(mode+'.c'), src/'sw/baremetal/phase12/nma_rc_app.c')
    shutil.copyfile(here/'run_board.py', work/'run_board.py')
    if mode == 'gemm':
        scripts = src/'fpga/xczu15eg/deployment'
        scripts.mkdir(parents=True)
        shutil.copyfile(root/'deploy/inspect_xsa.py', scripts/'inspect_xsa.py')
        shutil.copyfile(here/'build_gemm_vitis.py', scripts/'build_gemm_vitis.py')
    else:
        for group, name in [('operators', 'nma_ops_matrix.c'), ('benchmark', 'nma_cpu_baseline.c')]:
            shutil.copyfile(here/name, src/'sw'/group/name)
        shutil.copyfile(here/'relink.py', work/'relink.py')
print('Prepared source overlays at', out)
if sys.argv[2:] == ['--build']:
    work = out/'gemm'
    env = dict(os.environ, NMAFORGE_XSA=str(xsa), NMAFORGE_MODEL_DIR=str(root/'models'),
               NMAFORGE_SW_BUILD=str(work/'build'), NMAFORGE_PROFILE=manifest['profile'],
               NMAFORGE_PL_FREQ_MHZ='75', NMAFORGE_SW_COMMIT=manifest['sw_git_commit'],
               NMAFORGE_RESUME='')
    tool = Path(env['NMA_VITIS'])/'bin/vitis.bat'
    script = work/'source/fpga/xczu15eg/deployment/build_gemm_vitis.py'
    subprocess.run([str(tool), '-s', str(script)], env=env, cwd=work, check=True, timeout=3600)
    status = json.loads((work/'build/build_status.json').read_text())
    if status['stages'] != {'nma_v111_full_demo': 'PASS'}:
        raise RuntimeError('GEMM build failed')
    (work/'build.exit').write_text('0\n')
    for mode in ('inference', 'profile'):
        subprocess.run([sys.executable, str(out/mode/'relink.py')], check=True, timeout=300)
