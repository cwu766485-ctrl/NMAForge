from contextlib import ExitStack
from datetime import datetime, timezone
from pathlib import Path
import os
import json
import secrets
import struct
import subprocess
import sys
import threading

sys.dont_write_bytecode=True
stage=Path(__file__).resolve().parent
root=Path(os.environ['RC_PACKAGE']).resolve(strict=True)
sys.path.insert(0,str(root/'deploy'))
from deploy import digest, load_serial, preflight, read_verified_manifest, validate_jtag

manifest=read_verified_manifest(root)
preflight(root,manifest['profile'],manifest['spad_bytes'],manifest['pl_freq_mhz'],manifest)
if (manifest['profile']!='zu15eg_bringup_128k' or manifest['actual_pl_hz']!=74999252
    or manifest['timer_hz']!=33333000 or digest(root/'hw/cimforge_board.xsa')!='0b23e4fd6bd2aaf1091832d15a4d2c1dbef913641303e4fa46d223546707e3de'):
    raise ValueError('Expected the measured 75 MHz RC1b platform')
build=stage/'build'
if (stage/'build.exit').read_text().strip()!='0':
    raise ValueError('A53 firmware build did not pass')
status=json.loads((build/'build_status.json').read_text())
if (status['xsa_sha256']!=digest(root/'hw/cimforge_board.xsa') or
    status['stages']!={'nma_v111_full_demo':'PASS'} or
    'sw/baremetal/phase12/nma_rc_app.c' not in status['source_sha256'] or
    (stage.name!='gemm' and len(status['source_sha256'])!=3 and status.get('experiment')!='phase13') or
    any(digest(stage/'source'/name)!=value for name,value in status['source_sha256'].items())):
    raise ValueError('Build provenance mismatch')
elf=build/'nma_v111_full_demo.elf'
if digest(elf)!=status['elf_sha256']:
    raise ValueError('Rebuilt ELF hash mismatch')
with elf.open('rb') as f:
    data=f.read(64)
    if data[:6]!=b'\x7fELF\x02\x01' or struct.unpack_from('<HH',data,16)!=(2,183):
        raise ValueError('Expected AArch64 executable')
    phoff=struct.unpack_from('<Q',data,32)[0]
    entsize,num=struct.unpack_from('<HH',data,54)
    load_count=0
    for i in range(num):
        f.seek(phoff+entsize*i)
        kind,_,_,_,phys,_,mem,_=struct.unpack('<IIQQQQQQ',f.read(56))
        if kind==1 and mem:
            if not (manifest['ddr_window'][0]<=phys<phys+mem<=manifest['ddr_window'][1]):
                raise ValueError('ELF phdr outside the verified DDR window')
            load_count+=1
    if not load_count:
        raise ValueError('No program load segments')
vitis=Path(os.environ['NMA_VITIS'])
nm,=vitis.glob('gnu/aarch64/**/aarch64-none-elf-nm.exe')
if status.get('experiment') == 'phase13':
    if (status['fixture_sha256'] != digest(root/'models/model_fixture.h')
        or status['config_sha256'] != digest(root/'models/nma_fpga_build_config.h')
        or not {'sw/operators/nma_rows.c','sw/operators/nma_resident.c',
                'sw/models/nma_model_tiny_gpt2.c','sw/models/nma_model_tiny_vit.c'}
                <= status['source_sha256'].keys()):
        raise ValueError('Phase 13 fixture, config or source mismatch')
if sys.argv[1:] == ['--preflight']:
    print('ELF and platform preflight PASS. No board access.')
    sys.exit(0)
if sys.argv[1:]:
    raise SystemExit('Only --preflight or no arguments supported')
out=stage/'evidence'/datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
out.mkdir(parents=True)
nonce=secrets.token_hex(4)
info={'domain':'Actual FPGA Measurement','nonce':nonce,'elf_sha256':digest(elf),
      'xsa_sha256':status['xsa_sha256'],'timer_hz':manifest['timer_hz'],
      'pl_hz':manifest['actual_pl_hz'],'reference_profile':manifest['profile']}
if status.get('experiment') == 'phase13':
    info['experiment']='phase13'
    info['build_status_sha256']=digest(build/'build_status.json')
    (out/'build_status.json').write_bytes((build/'build_status.json').read_bytes())
(out/'run.json').write_text(json.dumps(info,indent=2)+'\n')
env=dict(os.environ,RC_PACKAGE=str(root),RC_STAGE='8',RC_ELF=str(elf),RC_NONCE=nonce,RC_RUNTIME='3',
         RC_REPEATS='1',RC_NM=str(nm),RC_SERVER=os.environ['RC_SERVER'],RC_TIMEOUT='180',
         RC_PART=manifest['part'].split('-')[0],RC_SPAD=str(manifest['spad_bytes']),RC_VERSION=str(manifest['hw_version']))
serial=load_serial(root)
done=threading.Event()
def collect(uart,log):
    while not done.is_set():
        log.write(uart.read(4096))
        log.flush()
with ExitStack() as stack:
    uart=stack.enter_context(serial.Serial(os.environ['NMA_BOARD_UART'],115200,timeout=.2))
    log=stack.enter_context((out/'uart.log').open('wb'))
    uart.reset_input_buffer()
    reader=threading.Thread(target=collect,args=(uart,log),daemon=True)
    reader.start()
    try:
        with (out/'jtag.log').open('w') as f:
            run=subprocess.run([str(vitis/'bin/xsdb.bat'),str(root/'deploy/jtag_rc.tcl')],env=env,
                               stdout=f,stderr=subprocess.STDOUT,timeout=300)
        done.wait(1)
    finally:
        done.set()
        reader.join(timeout=2)
print(out,flush=True)
validate_jtag(run.returncode,(out/'jtag.log').read_text(errors='replace'),nonce)
if (out/'uart.log').read_text(errors='replace').splitlines().count(f'RC_END stage=8 nonce={nonce} result=0')!=1:
    raise ValueError('Missing nonce-bound firmware success')
print('Firmware complete. Validate the capture with the matching summarizer.',flush=True)
