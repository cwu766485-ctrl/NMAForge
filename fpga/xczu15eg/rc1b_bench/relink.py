"""Compile three experimental translation units against the board-validated BSP."""
from pathlib import Path
import hashlib
import os
import json
import subprocess

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

stage=Path(__file__).resolve().parent
package=Path(os.environ['RC_PACKAGE']).resolve(strict=True)
base=stage.parent/'gemm'/'build'
ws=base/'workspace'
app=ws/'nma_v111_full_demo'
bsp=ws/'nma_board/export/nma_board/sw/rc_a53'
gcc=Path(os.environ['NMA_VITIS'])/'gnu/aarch64/nt/aarch64-none/bin/aarch64-none-elf-gcc.exe'
xsa=package/'hw/cimforge_board.xsa'
xsa_hash=sha(xsa)
if xsa_hash!=json.loads((base/'build_status.json').read_text())['xsa_sha256']:
    raise ValueError('BSP/XSA provenance mismatch')
out=stage/'build'
out.mkdir()
fixture=package/'models'
files={'rc_stage.c':'sw/baremetal/phase12/nma_rc_app.c',
       'nma_cpu_baseline.c':'sw/benchmark/nma_cpu_baseline.c',
       'nma_ops_matrix.c':'sw/operators/nma_ops_matrix.c'}
flags=[str(gcc),'-DSDT','-O2','-g3','-Wall','-Wextra','-U__clang__',f'-specs={bsp.as_posix()}/Xilinx.spec',
       f'-I{app.as_posix()}/src',f'-I{fixture.as_posix()}',f'-isystem{bsp.as_posix()}/include']
def run(command):
    print(subprocess.list2cmdline(command),flush=True)
    subprocess.run(command,check=True,cwd=out)
objects=[]
for name,relative in files.items():
    source=stage/'source'/relative
    dest=out/(name+'.obj')
    run([*flags,'-DRC_STAGE=8','-c',str(source),'-o',str(dest)])
    objects.append(str(dest))
for f in sorted((app/'build/CMakeFiles/nma_v111_full_demo.elf.dir').glob('*.c.obj')):
    if f.name.removesuffix('.obj') not in files:
        if f.name.removesuffix('.c.obj') not in ('nma_hal_xilinx',):
            candidates=[p for p in (stage/'source/sw').rglob(f.name.removesuffix('.obj')) if p.is_file()]
            if len(candidates)!=1 or sha(candidates[0])!=sha(app/'src'/f.name.removesuffix('.obj')):
                raise ValueError(f'Object source mismatch: {f.name}')
        objects.append(str(f))
elf=out/'nma_v111_full_demo.elf'
linker=app/'src/lscript.ld'
run([*flags,f'-Wl,-Map={out.as_posix()}/nma_inference.map',*objects,'-o',str(elf),
     f'-Wl,-T,{linker.as_posix()}',f'-L{bsp.as_posix()}/lib',
     *(['-Wl,--wrap=nma_rt_stage_to_spad','-Wl,--wrap=nma_rt_read_from_spad','-Wl,--wrap=nma_spad_write','-Wl,--wrap=nma_spad_read','-Wl,--wrap=nma_dma_load','-Wl,--wrap=nma_dma_store','-Wl,--wrap=nma_submit','-Wl,--wrap=nma_submit_batch','-Wl,--wrap=nma_wait','-Wl,--wrap=nma_wait_all',] if stage.name=='profile' else []),
     '-Wl,--start-group,-lxilstandalone,-lxiltimer,-lxil,-lgcc,-lc','-Wl,--end-group'])
info={'xsa_sha256':xsa_hash,'stages':{'nma_v111_full_demo':'PASS'},
      'source_sha256':{name:sha(stage/'source'/name) for name in files.values()},
      'base_build_status_sha256':sha(base/'build_status.json'),
      'linker_sha256':sha(linker),'elf_sha256':sha(elf)}
(out/'build_status.json').write_text(json.dumps(info,indent=2)+'\n')
(stage/'build.exit').write_text('0\n')
