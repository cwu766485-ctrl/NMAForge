#!/usr/bin/env python3
"""Package genuine artifacts and preparation sources; mark incomplete sets BLOCKED."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import zipfile
from deploy import MODELS, STAGES, digest, verify_profile, hardware_artifacts
from inspect_xsa import inspect
from summarize_vivado import summarize


def copy_dir(src, dst):
    shutil.copytree(src, dst, ignore=shutil.ignore_patterns('__pycache__', 'build', '*.pyc', '.git'), dirs_exist_ok=True)


def fields(path):
    return dict(line.strip().split('=',1) for line in path.read_text().splitlines() if '=' in line)


def aarch64_executable(path):
    header = path.read_bytes()[:64]
    return len(header)>=64 and header[:6]==b'\x7fELF\x02\x01' and int.from_bytes(header[16:18],'little')==2 and int.from_bytes(header[18:20],'little')==183


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--repo',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--models',type=Path,required=True);p.add_argument('--evidence',type=Path,required=True);p.add_argument('--profile',default='zu15eg_bringup');p.add_argument('--freq',type=int,default=100);p.add_argument('--board-dir',type=Path);p.add_argument('--sw-dir',type=Path);p.add_argument('--ooc-summary',type=Path);p.add_argument('--manifest-copy',type=Path);p.add_argument('--source-snapshot',type=Path);p.add_argument('--board-status',choices=['BLOCKED','FAIL','NOT RUN'],default='BLOCKED');p.add_argument('--a53-status',choices=['BLOCKED','FAIL','NOT RUN'],default='BLOCKED')
    p.add_argument('--docs-dir',type=Path,help='Current release reports, separate from the frozen implementation inputs')
    a=p.parse_args();repo=a.repo.resolve();out=a.out.resolve();out.mkdir(parents=True,exist_ok=False)
    commit=subprocess.check_output(['git','-C',str(repo),'rev-parse','HEAD'],text=True).strip();dirty=bool(subprocess.check_output(['git','-C',str(repo),'status','--short'],text=True).strip())
    cfg=json.loads((repo/'config/profiles'/f'{a.profile}.json').read_text());params=cfg['parameters'];f=cfg['fpga']
    m=dict(schema=1,git_commit=commit,git_dirty=dirty,profile=a.profile,part=f['part'],spad_bytes=params['SPAD_WORDS_PER_BANK']*16,cnm=params['ENABLE_CNM'],matrix_b_cache=params['ENABLE_MATRIX_B_CACHE'],dma_burst=params['DMA_MAX_BURST_BEATS'],pl_freq_mhz=a.freq,ila=f['enable_ila'],mmio_base=f['mmio_base'],hw_version=f['hw_version'],generated_utc=datetime.now(timezone.utc).isoformat(),vivado_version='2026.1',vitis_version='2026.1 XSCT disabled; 2024.1 XSCT available',ddr_window=None,actual_board_parameters=None,full_board_implementation=a.board_status,a53_build=a.a53_status,timing={},drc='NOT RUN',release_status='BLOCKED',actual_fpga_measurement='BOARD REQUIRED')
    verify_profile(m,a.profile,None,a.freq)
    snapshot_match=False
    if a.source_snapshot:
        # Only implementation inputs used by the board build. The staged copy
        # has no Git metadata; match actual files byte-for-byte to the frozen tree.
        src=a.source_snapshot.resolve();names=[str(x.relative_to(repo)) for x in (repo/'rtl').rglob('*') if x.is_file()]
        names += ['fpga/xczu15eg/ai_accel_rtl.tcl','fpga/xczu15eg/scripts/build_board.tcl','fpga/xczu15eg/scripts/spad_config.tcl',f'config/profiles/{a.profile}.json']
        if (repo/'fpga/xczu15eg/scripts/configure_vivado_threads.tcl').is_file():
            names.append('fpga/xczu15eg/scripts/configure_vivado_threads.tcl')
        hashes={name:digest(src/name) for name in names}
        snapshot_match=all(hashes[name]==digest(repo/name) for name in names)
        m['board_source_snapshot']={'matches_frozen_commit':snapshot_match,'sha256':hashes}
    copy_dir(repo/'fpga/xczu15eg/deployment',out/'deploy');copy_dir(a.models,out/'models')
    # Rebuildable source tree excludes vendor material, old generated outputs and caches.
    for name in ('rtl','config','sw'): copy_dir(repo/name,out/'source'/name)
    for name in ('scripts','deployment'): copy_dir(repo/'fpga/xczu15eg'/name,out/'source/fpga/xczu15eg'/name)
    for filename in ('ai_accel_rtl.tcl','README.md','BOARD_REFERENCE.md'):
        shutil.copy2(repo/'fpga/xczu15eg'/filename,out/'source/fpga/xczu15eg'/filename)
    docs_dir=a.docs_dir.resolve() if a.docs_dir else repo/'docs/verification'
    for filename in ('V1_11_FPGA_DEPLOYMENT_READINESS.md','V1_11_BOARD_BRINGUP_CHECKLIST.md','V1_11_FPGA_DEBUG_GUIDE.md','V1_11_DEPLOYMENT_TEST_REPORT.md'):
        path=docs_dir/filename
        if path.is_file(): shutil.copy2(path,out/filename)
    reports=out/'reports';reports.mkdir()
    if (a.evidence/'deps').is_dir(): copy_dir(a.evidence/'deps',out/'deps')
    if (a.evidence/'vendor_reference_audit.json').is_file(): m['reference_audit']=json.loads((a.evidence/'vendor_reference_audit.json').read_text())
    for name in ('board_source_snapshot.json','sw_snapshot.json','preimpl_compiler_source_match.json','xsa_wrong_profile.log','xsa_wrong_freq.log','profile_generator.log','dryrun_windows_v2.log','offline_windows_final.log','pyserial_windows.log','powershell_parse.log','ila_internal_audit_driver.log','ila_internal_audit_b_driver.log','ila_internal_audit_c_driver.log','ila_internal_audit_d_driver.log','ila_net_query_driver.log','rtl_128k.log','dryrun_windows_auto_final.log','vitis_clean_retry2.log','vitis_final.log'):
        path=a.evidence/name
        if path.is_file(): shutil.copy2(path,reports/name)
    for log in ('vivado_version.log','xsct_version.log','xsct_2024_version.log','cross_compile.log','offline_test.log','model_prepare.log','profile_checks.log','board_driver.log','rtl_driver.log','host_regress.log'):
        if (a.evidence/log).is_file(): shutil.copy2(a.evidence/log,reports/log)
    for log in ('model_fixture_mock.log','offline_windows.log','xsdb_2026_version.log','preimpl_xsa_inspection.json','board_100c_driver.log','vitis_pre_b_driver.log'):
        if (a.evidence/log).is_file(): shutil.copy2(a.evidence/log,reports/log)
    if (a.evidence/'preimpl_xsa_inspection.json').is_file(): m['preimplementation_xsa_inspection']=json.loads((a.evidence/'preimpl_xsa_inspection.json').read_text())
    if (a.evidence/'preimpl_sw/build_review.json').is_file():
        pre=out/'preimplementation';pre.mkdir()
        shutil.copy2(a.evidence/'cimforge_board_preimpl.xsa',pre/'cimforge_board_preimpl.xsa')
        copy_dir(a.evidence/'preimpl_sw',pre/'sw')
        m['preimplementation_a53_build']=json.loads((a.evidence/'preimpl_sw/build_review.json').read_text())
        m['preimplementation_a53_build']['domain']='A53 BSP/ELF Build (preimplementation XSA)'
    if (a.evidence/'ila_reports').is_dir(): copy_dir(a.evidence/'ila_reports',reports/'ila')
    for log in a.evidence.glob('jtag_mock_*.log'): shutil.copy2(log,reports/log.name)
    if (a.evidence/'ooc_reports').is_dir(): copy_dir(a.evidence/'ooc_reports',reports/'ooc')
    if (a.evidence/'board_synth_reports').is_dir(): copy_dir(a.evidence/'board_synth_reports',reports/'board_synth')
    if a.ooc_summary and a.ooc_summary.is_file(): m['vivado_ooc']=json.loads(a.ooc_summary.read_text())
    else: m['vivado_ooc']={'status':'NOT RUN'}
    if a.board_dir:
        board=a.board_dir.resolve(); summary=fields(board/'reports/board_summary.txt')
        checks=(summary.get('PROFILE')==a.profile,summary.get('PART')==m['part'],int(summary.get('SPAD_BYTES',0))==m['spad_bytes'],int(summary.get('ENABLE_CNM',-1))==m['cnm'],int(summary.get('ENABLE_MATRIX_B_CACHE',-1))==m['matrix_b_cache'],int(summary.get('DMA_MAX_BURST_BEATS',0))==m['dma_burst'],int(summary.get('PL_FREQ_MHZ',0))==a.freq,int(summary.get('ENABLE_ILA',-1))==m['ila'],(summary.get('GIT_COMMIT')==commit and summary.get('GIT_DIRTY')=='0') or snapshot_match,not dirty)
        if not all(checks): raise ValueError('Board summary/source/profile mismatch')
        m['timing']={'setup_wns_ns':float(summary['SETUP_SLACK_NS']),'hold_whs_ns':float(summary['HOLD_SLACK_NS'])};m['drc']='PASS' if summary['DRC_ERRORS']=='0' else 'FAIL'
        m['vivado_version']=summary['VIVADO_VERSION'];m['actual_board_parameters']={k:summary[k] for k in ('PART','PL_FREQ_MHZ','SPAD_BYTES','ENABLE_CNM','ENABLE_MATRIX_B_CACHE','DMA_MAX_BURST_BEATS','ENABLE_ILA')}
        copy_dir(board/'reports',reports/'board')
        m['board_report_summary']=summarize(board/'reports')
        m['full_board_implementation']='PASS' if min(m['timing'].values())>=0 and m['drc']=='PASS' else 'FAIL'
        xsa_info=inspect(board/'cimforge_board.xsa',cfg,a.freq,bool(m['ila']))
        if not xsa_info['bitstream_in_xsa'] or xsa_info['bit_sha256']!=digest(board/'cimforge_board.bit') or xsa_info['psu_init_sha256']!=digest(board/'psu_init.tcl'): raise ValueError('BIT or PSU_INIT differs from XSA')
        m['actual_pl_hz']=xsa_info['actual_pl_hz'];m['xsa_inspection']=xsa_info
        review_path=board/'reports/release_review.json'
        review=json.loads(review_path.read_text()) if review_path.is_file() else {}
        m['board_report_review']=review
        release_hw=(m['full_board_implementation']=='PASS' and review.get('unconstrained_paths')=='PASS' and review.get('methodology')=='PASS' and review.get('xsa_sha256')==digest(board/'cimforge_board.xsa'))
        hw_prefix=out/'hw' if release_hw else out/'nondeployable'/'hw'
        hw_prefix.mkdir(parents=True)
        for name in hardware_artifacts(m['ila']):
            if name.startswith('hw/'): shutil.copy2(board/Path(name).name,hw_prefix/Path(name).name)
    else:
        release_hw=False
    if a.sw_dir and a.board_dir:
        sw=a.sw_dir.resolve();build=json.loads((sw/'build_review.json').read_text())
        if build.get('xsa_sha256')!=digest(a.board_dir/'cimforge_board.xsa') or build.get('git_commit')!=commit or build.get('status')!='PASS' or build.get('linker_map_review')!='PASS' or build.get('bsp_review')!='PASS': raise ValueError('A53 build review mismatch')
        sw_prefix=out/'sw' if release_hw else out/'nondeployable'/'sw'
        sw_prefix.mkdir(parents=True)
        fsbl_name='sw/cimforge_fsbl.elf'
        for name in [fsbl_name]+[f'sw/{s}.elf' for s in STAGES]:
            src=sw/Path(name).name
            if not aarch64_executable(src): raise ValueError(f'Not AArch64 executable: {src.name}')
            expected=build['fsbl_sha256'] if name==fsbl_name else build['applications'][src.stem]['sha256']
            if expected!=digest(src): raise ValueError(f'ELF build review hash mismatch: {src.name}')
            shutil.copy2(src,sw_prefix/src.name)
        for stage in STAGES:
            for suffix in ('.map','.ld','.nm.txt','.segments.txt'):
                shutil.copy2(sw/(stage+suffix),sw_prefix/(stage+suffix))
        m['a53_build']='PASS';m['vitis_version']=build['vitis_version'];m['ddr_window']=build['ddr_window'];m['release_status']='PASS' if release_hw else 'BLOCKED';shutil.copy2(sw/'build_review.json',reports/'build_review.json')
    m['missing_artifacts']=[x for x in hardware_artifacts(m['ila'])+[f'sw/{s}.elf' for s in STAGES]+MODELS if not (out/x).is_file()]
    if m['missing_artifacts']: m['release_status']='BLOCKED'
    (out/'README_RC1.md').write_text(f'# NMAForge V1.11 ZU15EG RC1\n\nRelease status **{m["release_status"]}**. See V1_11_BUILD_MANIFEST.json and SHA256SUMS.\n\nMissing required deployment artifacts: {m["missing_artifacts"]}.\n')
    m['files']={x.relative_to(out).as_posix():digest(x) for x in sorted(out.rglob('*')) if x.is_file()}
    manifest=out/'V1_11_BUILD_MANIFEST.json';manifest.write_text(json.dumps(m,indent=2)+'\n');(out/'SHA256SUMS').write_text(''.join(f'{h}  {name}\n' for name,h in sorted({**m['files'],manifest.name:digest(manifest)}.items())))
    if a.manifest_copy: shutil.copy2(manifest,a.manifest_copy)
    archive=out.parent/'NMAForge_V1.11_ZU15EG_RC1.zip'
    if archive.exists(): raise FileExistsError(archive)
    with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED) as z:
        for x in sorted(out.rglob('*')):
            if x.is_file(): z.write(x,x.relative_to(out))
    print(f'{m["release_status"]}: {archive}; missing={len(m["missing_artifacts"])}')

if __name__=='__main__': main()
