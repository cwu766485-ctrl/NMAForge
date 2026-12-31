"""Cross-compile all application sources using the verified RC1b standalone BSP."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('stage', type=Path, help='new output directory outside the package')
parser.add_argument('--base', type=Path, required=True, help='RC1b GEMM Vitis build with workspace')
args = parser.parse_args()
stage = args.stage.resolve()
base = args.base.resolve(strict=True)
root = Path(os.environ['RC_PACKAGE']).resolve(strict=True)
if root in stage.parents or base in stage.parents:
    parser.error('Keep stage separate from release and BSP')
sys.dont_write_bytecode = True
sys.path.insert(0, str(root/'deploy'))
from deploy import digest, preflight, read_verified_manifest

manifest = read_verified_manifest(root)
preflight(root, 'zu15eg_bringup_128k', 131072, 75, manifest)
ws = base/'workspace'
app = ws/'nma_v111_full_demo'
bsp = ws/'nma_board/export/nma_board/sw/rc_a53'
linker = app/'src/lscript.ld'
xsa = digest(root/'hw/cimforge_board.xsa')
fixture = digest(root/'models/model_fixture.h')
config = digest(root/'models/nma_fpga_build_config.h')
previous = json.loads((base/'build_status.json').read_text())
if (xsa != '0b23e4fd6bd2aaf1091832d15a4d2c1dbef913641303e4fa46d223546707e3de'
        or previous['xsa_sha256'] != xsa or digest(ws/'nma_board/hw/cimforge_board.xsa') != xsa
        or previous['stages'] != {'nma_v111_full_demo': 'PASS'}
        or fixture != 'e03a2cbe9a26fa2313ae66071910fd39c3e335241acc65231f86d16866e87a4d'
        or previous['model_fixture_sha256'] != fixture
        or config != digest(app/'src/nma_fpga_config.h')
        or manifest['timer_hz'] != 33333000 or manifest['actual_pl_hz'] != 74999252):
    raise ValueError('RC1b BSP, fixture or clock mismatch')
stage.mkdir(parents=True)
out = stage/'build'
out.mkdir()
src = stage/'source/sw'
for group in ['include','driver','golden','runtime','operators','benchmark','models','hal/xilinx']:
    source = here.parents[2]/'sw'/group
    (src/group).mkdir(parents=True)
    for path in source.glob('*.[ch]'):
        shutil.copyfile(path, src/group/path.name)
phase = src/'baremetal/phase12'
phase.mkdir(parents=True)
shutil.copyfile(here.parents[2]/'sw/baremetal/phase12/model_image.h', phase/'model_image.h')
shutil.copyfile(here/'inference.c', phase/'nma_rc_app.c')
shutil.copyfile(here/'nma_ops_matrix.c', src/'operators/nma_ops_matrix.c')
shutil.copyfile(here/'nma_cpu_baseline.c', src/'benchmark/nma_cpu_baseline.c')
shutil.copyfile(root/'models/nma_fpga_build_config.h', src/'include/nma_fpga_config.h')
shutil.copyfile(here/'run_board.py', stage/'run_board.py')
tool = Path(os.environ['NMA_VITIS'])/'gnu/aarch64/nt/aarch64-none/bin'
gcc = tool/'aarch64-none-elf-gcc.exe'
flags = [str(gcc), '-std=gnu11', '-DSDT', '-DNMA_PHASE13', '-DRC_STAGE=8', '-O2',
         '-g3', '-Wall', '-Wextra', '-U__clang__', f'-specs={bsp.as_posix()}/Xilinx.spec',
         f'-I{src.as_posix()}/include', f'-I{src.as_posix()}/hal/xilinx', f'-I{phase.as_posix()}',
         f'-I{root.as_posix()}/models', f'-isystem{bsp.as_posix()}/include']
objects = []
for path in sorted(src.rglob('*.c')):
    obj = out/(path.stem+'.o')
    if obj in objects:
        raise ValueError('Duplicate object name')
    subprocess.run([*flags, '-c', path, '-o', obj], cwd=out, check=True, timeout=120)
    objects.append(obj)
elf = out/'nma_v111_full_demo.elf'
subprocess.run([*flags, *objects, '-o', elf, '-Wl,-Map=phase13.map', f'-Wl,-T,{linker.as_posix()}',
                f'-L{bsp.as_posix()}/lib', '-Wl,--start-group,-lxilstandalone,-lxiltimer,-lxil,-lgcc,-lc',
                '-Wl,--end-group'], cwd=out, check=True, timeout=120)
symbols = subprocess.check_output([tool/'aarch64-none-elf-nm.exe','-g',elf], text=True)
defined = {line.split()[-1] for line in symbols.splitlines() if len(line.split()) == 3}
if not {'main','_exit','nma_rc_result','nma_rc_nonce','nma_rc_runtime','nma_resident_head',
        'nma_rows_layernorm','nma_resident_ffn','nma_prepare_weights'} <= defined:
    raise ValueError('Incomplete JTAG or Phase 13 symbols')
info = dict(experiment='phase13', xsa_sha256=xsa, fixture_sha256=fixture, config_sha256=config,
            linker_sha256=digest(linker), elf_sha256=digest(elf), stages={'nma_v111_full_demo':'PASS'},
            gcc=subprocess.check_output([gcc,'-dumpfullversion'], text=True).strip(),
            source_sha256={p.relative_to(stage/'source').as_posix():digest(p)
                           for p in sorted(src.rglob('*.[ch]'))})
(out/'build_status.json').write_text(json.dumps(info,indent=2)+'\n')
(stage/'build.exit').write_text('0\n')
subprocess.run([sys.executable,stage/'run_board.py','--preflight'],check=True,timeout=180)
print('Phase 13 AArch64 build', len(objects), 'objects, ELF SHA256',info['elf_sha256'])
