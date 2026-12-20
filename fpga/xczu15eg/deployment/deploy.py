#!/usr/bin/env python3
"""Portable RC deployment. Offline rehearsal never invokes XSCT or serial hardware."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
import threading
import time
from inspect_xsa import inspect
from paired_uart import parse as parse_pairs, expected_crc, write_results
from datetime import datetime, timezone

STAGES = ['01_ps_hello', '02_ddr_test', '03_nma_probe', '04_nma_compute',
          '05_nma_dma', '06_nma_irq', '07_nma_models', 'nma_v111_full_demo']
HARDWARE = ['hw/cimforge_board.bit', 'hw/cimforge_board.xsa', 'hw/cimforge_board.ltx',
            'hw/psu_init.tcl', 'sw/cimforge_fsbl.elf']
MODELS = ['models/models.json', 'models/model_fixture.h'] + [f'models/{m}_{x}.bin' for m in ('gpt','vit') for x in ('input','weights','layers','logits')]
PROFILES = {'zu15eg_bringup': (524288,0,0,32), 'zu15eg_bringup_128k': (131072,0,0,32), 'zu15eg_bringup_128k_no_ila': (131072,0,0,32), 'fpga_optimized': (131072,1,1,16)}

def hardware_artifacts(ila):
    return [name for name in HARDWARE if ila or name != 'hw/cimforge_board.ltx']

class DeploymentError(RuntimeError):
    pass

def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1024*1024), b''):
            h.update(chunk)
    return h.hexdigest()

def verify_files(root, files, required):
    for name in required:
        if name not in files:
            raise DeploymentError(f'missing manifest entry: {name}')
    for name, expected in files.items():
        p = root / name
        if not p.resolve().is_relative_to(root.resolve()) or not p.is_file():
            raise DeploymentError(f'missing or unsafe artifact: {name}')
        if digest(p) != expected:
            raise DeploymentError(f'hash mismatch: {name}')

def verify_profile(m, profile, spad, freq):
    if m.get('profile') != profile or profile not in PROFILES:
        raise DeploymentError('profile mismatch')
    expected = PROFILES[profile]
    actual = tuple(m.get(k) for k in ('spad_bytes','cnm','matrix_b_cache','dma_burst'))
    if actual != expected or (spad is not None and spad != actual[0]):
        raise DeploymentError('SPAD or functional parameter mismatch')
    if m.get('ila') != int(profile != 'zu15eg_bringup_128k_no_ila'):
        raise DeploymentError('ILA profile mismatch')
    if m.get('pl_freq_mhz') != freq or freq not in (75,100,150,200,250):
        raise DeploymentError('frequency mismatch')
    if m.get('part') != 'xczu15eg-ffvb1156-2-i' or m.get('mmio_base') != 0xa0000000 or m.get('hw_version') != 0x1000000a:
        raise DeploymentError('part/MMIO/version mismatch')

def read_verified_manifest(root):
    mf=root/'V1_11_BUILD_MANIFEST.json'
    m = json.loads(mf.read_text())
    sums={}
    for line in (root/'SHA256SUMS').read_text().splitlines():
        h,sep,name=line.partition('  ')
        if not sep or name in sums: raise DeploymentError('invalid SHA256SUMS')
        sums[name]=h
    if sums!={**m['files'],mf.name:digest(mf)}: raise DeploymentError('SHA256SUMS and manifest mismatch')
    verify_files(root,m['files'],MODELS)
    return m


def preflight(root, profile, spad, freq, manifest=None):
    m=manifest if manifest is not None else read_verified_manifest(root)
    verify_profile(m, profile, spad, freq)
    model = json.loads((root/'models/models.json').read_text())
    for key, count, macs in [('gpt',4096,3538944),('vit',16,3343360)]:
        if model[key]['layers'] != 4 or model[key]['layer_elements'] != 1024 or model[key]['outputs'] != count or model[key]['useful_macs'] != macs:
            raise DeploymentError('model incomplete or wrong shape/MAC')
        for suffix in ('input','weights','layers','logits'):
            name=f'{key}_{suffix}.bin'; file=root/'models'/name
            if model['files'][name]['sha256']!=digest(file) or model['files'][name]['bytes']!=file.stat().st_size:
                raise DeploymentError('model data checksum mismatch')
    if m.get('release_status') != 'PASS' or m.get('full_board_implementation') != 'PASS' or m.get('a53_build') != 'PASS':
        raise DeploymentError('deployment package BLOCKED: matched board/ELF build not released')
    if m.get('git_dirty') is not False or m.get('timing',{}).get('setup_wns_ns',-1)<0 or m.get('timing',{}).get('hold_whs_ns',-1)<0 or m.get('drc')!='PASS':
        raise DeploymentError('release timing/DRC/source gate failed')
    verify_files(root, m['files'], hardware_artifacts(m['ila'])+[f'sw/{s}.elf' for s in STAGES])
    cfg=json.loads((root/'source/config/profiles'/f'{profile}.json').read_text())
    xsa=inspect(root/'hw/cimforge_board.xsa',cfg,freq,bool(m['ila']))
    if not xsa['bitstream_in_xsa'] or xsa['actual_pl_hz']!=m.get('actual_pl_hz') or xsa['bit_sha256']!=digest(root/'hw/cimforge_board.bit') or xsa['psu_init_sha256']!=digest(root/'hw/psu_init.tcl'):
        raise DeploymentError('XSA clock or bitstream mismatch')
    if m.get('paired_benchmark'):
        if m.get('fully_routed')!='PASS':
            raise DeploymentError('full routed design gate failed')
        t=m.get('board_report_summary',{}).get('routed_timing',{})
        if any(t.get(k)!=0 for k in ('setup_tns_ns','hold_ths_ns','setup_failing_endpoints','hold_failing_endpoints','pulse_tns_ns','pulse_failing_endpoints','no_clock','unconstrained_internal_endpoints')) or t.get('pulse_wns_ns',-1)<0:
            raise DeploymentError('routed timing endpoint gate failed')
        b=json.loads((root/'reports/build_review.json').read_text())
        if (b.get('git_commit')!=m['sw_git_commit'] or b.get('xsa_sha256')!=digest(root/'hw/cimforge_board.xsa') or
            any(b.get(k)!=m.get(k) for k in ('cpu_hz','timer_hz','gcc_version','paired_benchmark')) or
            b.get('model_fixture_sha256')!=digest(root/'models/model_fixture.h') or
            b.get('build_config_sha256')!=digest(root/'models/nma_fpga_build_config.h')):
            raise DeploymentError('software/XSA/fixture build review mismatch')
        if b.get('fsbl_sha256')!=digest(root/'sw/cimforge_fsbl.elf') or any(b['applications'][s]['sha256']!=digest(root/f'sw/{s}.elf') for s in STAGES):
            raise DeploymentError('ELF differs from matched build review')
    return m

def plan(mode):
    return list(range(1,7)) if mode=='Bringup' else [7] if mode in ('Models','Stability') else [8] if mode=='Benchmark' else list(range(1,9))

def validate_uart(text, stage, nonce, runtime, benchmark=False, repeats=1):
    begin=f'RC_BEGIN stage={stage} nonce={nonce}'
    end=f'RC_END stage={stage} nonce={nonce} result=0'
    lines=[x.strip() for x in text.splitlines()]
    if lines.count(begin)!=1 or lines.count(end)!=1 or lines.index(end)<=lines.index(begin):
        raise DeploymentError('UART timeout, stale log, or nonzero return')
    section=lines[lines.index(begin):lines.index(end)+1]
    if any('RC_CHECK_FAIL' in x for x in section):
        raise DeploymentError('Golden or application mismatch')
    if stage==7 and repeats>1:
        expected=[line for i in range(1,repeats+1) for line in (f'RC_MODEL TinyGPT2 {runtime} PASS',f'RC_MODEL TinyViT {runtime} PASS',f'RC_STABILITY {i} PASS')]
        if [line for line in section if line.startswith(('RC_MODEL ','RC_STABILITY '))]!=expected:
            raise DeploymentError('stability iteration or Golden mismatch')
        return section
    if stage in (7,8):
        for model in ('TinyGPT2','TinyViT'):
            if section.count(f'RC_MODEL {model} {runtime} PASS')!=1:
                raise DeploymentError('model incomplete or Golden mismatch')
            if benchmark:
                pattern=rf'RC_BENCH {model} {runtime} (\d+) (\d+) (\d+) (\d+) (\d+)'
                matches=[re.fullmatch(pattern,x) for x in section]; matches=[m for m in matches if m]
                if len(matches)!=1 or min(map(int,matches[0].groups()[:3]))<=0:
                    raise DeploymentError('benchmark parse failed')
                dma=list(map(int,matches[0].groups()[3:]))
                if (runtime=='M0' and any(dma)) or (runtime!='M0' and not all(dma)):
                    raise DeploymentError('benchmark DMA counters do not match Runtime mode')
    return section

def validate_jtag(returncode, log, nonce):
    if returncode or f'RC_JTAG_PASS nonce={nonce}' not in log.splitlines():
        raise DeploymentError('JTAG failed or timed out')

def load_serial(root):
    wheel=root/'deps/pyserial-3.5-py2.py3-none-any.whl'
    if wheel.is_file(): sys.path.insert(0,str(wheel))
    try:
        import serial
    except ImportError as e:
        raise DeploymentError('pyserial is required for actual UART acquisition') from e
    return serial


def check_tools(root,args,expected):
    if not args.xsct or not args.nm: raise DeploymentError('Both XSDB/XSCT and AArch64 nm paths are required')
    if not Path(args.xsct).is_file() or not Path(args.nm).is_file(): raise DeploymentError('Required tool path is missing')
    ver=subprocess.run([args.xsct,str(root/'deploy'/'version.tcl')],capture_output=True,text=True,timeout=60)
    nm=subprocess.run([args.nm,'--version'],capture_output=True,text=True,timeout=30)
    if ver.returncode or expected not in ver.stdout or nm.returncode: raise DeploymentError('Tool version or AArch64 symbol utility mismatch')
    serial=load_serial(root)
    return {'xsdb':ver.stdout.strip(),'nm':nm.stdout.splitlines()[0],'pyserial':serial.__version__}


def execute(root, args, manifest, out):
    serial=load_serial(root)
    if not args.port or not args.xsct or not args.nm:
        raise DeploymentError('actual deployment requires --port, --xsct and --nm')
    results=[]
    for cold,stage in ((cold,stage) for cold in range(1,args.cold_runs+1) for stage in plan(args.mode)):
        nonce=secrets.token_hex(4); prefix=f'{stage:02}' if args.cold_runs==1 else f'{stage:02}_run{cold:02}'
        uart=out/f'{prefix}_uart.log'; jtag=out/f'{prefix}_jtag.log'
        stop=threading.Event()
        with serial.Serial(args.port,args.baud,timeout=0.2) as ser, uart.open('wb') as log:
            ser.reset_input_buffer()
            def collect():
                while not stop.is_set():
                    log.write(ser.read(4096));log.flush()
            reader=threading.Thread(target=collect,daemon=True);reader.start()
            env=os.environ.copy();env.update(RC_PACKAGE=str(root),RC_STAGE=str(stage),RC_ELF=str(root/'sw'/f'{STAGES[stage-1]}.elf'),RC_NONCE=nonce,RC_RUNTIME=args.runtime[1:],RC_REPEATS=str(args.repeats if args.mode=='Stability' else 1),RC_NM=args.nm,RC_SERVER=args.hw_server,RC_TIMEOUT=str(args.timeout),RC_PART=manifest['part'].split('-')[0],RC_SPAD=str(manifest['spad_bytes']),RC_VERSION=str(manifest['hw_version']))
            try:
                with jtag.open('w') as f:
                    ran=subprocess.run([args.xsct,str(root/'deploy'/'jtag_rc.tcl')],env=env,stdout=f,stderr=subprocess.STDOUT,timeout=args.timeout+180)
                time.sleep(1)
            finally:
                stop.set();reader.join(timeout=2)
        validate_jtag(ran.returncode,jtag.read_text(errors='replace'),nonce)
        section=validate_uart(uart.read_text(errors='replace'),stage,nonce,args.runtime,args.mode=='Benchmark',args.repeats if args.mode=='Stability' else 1)
        if args.mode=='Benchmark' and manifest.get('paired_benchmark'):
            rows=parse_pairs(section,nonce,manifest,expected_crc(root))
            write_results(out,rows)
        results.append({'stage':stage,'cold_run':cold,'status':'PASS','nonce':nonce,'uart':uart.name,'jtag':jtag.name})
        (out/'stages.json').write_text(json.dumps(results,indent=2))
    return results

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--mode',choices=['Preflight','DryRun','Bringup','Models','Benchmark','Stability'],default='Preflight')
    p.add_argument('--package',type=Path,default=Path(__file__).resolve().parents[1]);p.add_argument('--profile');p.add_argument('--spad',type=int);p.add_argument('--freq',type=int)
    p.add_argument('--runtime',choices=['M0','M3','M4'],default='M3');p.add_argument('--port');p.add_argument('--baud',type=int,default=115200);p.add_argument('--hw-server',default='tcp:127.0.0.1:3121');p.add_argument('--xsct');p.add_argument('--nm');p.add_argument('--tool-dir',type=Path);p.add_argument('--timeout',type=int,default=1800);p.add_argument('--out',type=Path,default=Path('deployment_runs'))
    p.add_argument('--repeats',type=int,choices=range(2,101),default=100)
    p.add_argument('--cold-runs',type=int,choices=range(1,4),default=1)
    a=p.parse_args()
    if a.cold_runs!=1 and a.mode not in ('Bringup','Stability'): p.error('--cold-runs only supported by Bringup and Stability')
    root=a.package.resolve();out=a.out.resolve()/datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ');out.mkdir(parents=True)
    if a.tool_dir:
        if not a.xsct:
            xsdb=a.tool_dir/'bin'/('xsdb.bat' if os.name=='nt' else 'xsdb')
            a.xsct=str(xsdb if xsdb.is_file() else a.tool_dir/'bin'/('xsct.bat' if os.name=='nt' else 'xsct'))
        if not a.nm:
            matches=list(a.tool_dir.glob('gnu/aarch64/**/aarch64-none-elf-nm'+('.exe' if os.name=='nt' else '')))
            if len(matches)==1: a.nm=str(matches[0])
    report={'domain':'Offline Deployment Rehearsal' if a.mode in ('Preflight','DryRun') else 'Actual FPGA Measurement','mode':a.mode,'status':'BLOCKED','plan':[STAGES[s-1] for s in plan(a.mode)],'runtime':a.runtime}
    try:
        verified=read_verified_manifest(root)
        if a.profile is None: a.profile=verified['profile']
        if a.freq is None: a.freq=verified['pl_freq_mhz']
        if a.spad is None: a.spad=verified['spad_bytes']
        verify_profile(verified,a.profile,a.spad,a.freq)
        if a.xsct or a.nm or a.mode not in ('Preflight','DryRun'):
            report['tools']=check_tools(root,a,verified['vivado_version'])
        m=preflight(root,a.profile,a.spad,a.freq,verified)
        if a.mode=='Stability' and not m.get('paired_benchmark'): raise DeploymentError('Stability requires the RC1b/RC2 application')
        if a.mode in ('Preflight','DryRun'): report['status']='PASS'
        else: report['stages']=execute(root,a,m,out);report['status']='PASS'
    except (DeploymentError,OSError,ValueError,KeyError,subprocess.TimeoutExpired) as e:
        report['error']=str(e);report['status']='BLOCKED' if a.mode in ('Preflight','DryRun') or 'required' in str(e) or 'BLOCKED' in str(e) else 'FAIL'
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2));return 0 if report['status']=='PASS' else 1

if __name__=='__main__': sys.exit(main())
