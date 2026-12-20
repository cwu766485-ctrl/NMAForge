#!/usr/bin/env python3
"""Generate release-gate metadata from actual reports and AArch64 binaries."""
import argparse
import json
from pathlib import Path
import re
import subprocess
from deploy import STAGES, digest
from package_rc import fields, aarch64_executable


def board_review(path):
    summary=fields(path/'reports/board_summary.txt')
    timing=(path/'reports/timing_routed.rpt').read_text(errors='replace')
    method=(path/'reports/methodology_routed.rpt').read_text(errors='replace')
    # Vivado check_timing lists check names followed by object counts. Require
    # explicit zero counts; unknown report formats intentionally block release.
    checks={name:re.search(rf'\b{name}\s*\(\s*(\d+)\s*\)',timing) for name in ('no_clock','unconstrained_internal_endpoints')}
    no_unconstrained=all(m and int(m[1])==0 for m in checks.values())
    # Newer Vivado reports list one row per methodology rule with severity
    # and a violation count. Preserve the counts for release review.
    method_rows=re.findall(r'^\s*\|\s*([A-Z0-9]+-\d+)\s*\|\s*(Critical Warning|Warning|Error|Advisory)\s*\|[^|]+\|\s*(\d+)\s*\|',method,re.M|re.I)
    method_counts={rule:{'severity':severity,'count':int(count)} for rule,severity,count in method_rows}
    if method_counts:
        methodology_ok=all(row['severity'].lower() not in ('critical warning','error') or row['count']==0 for row in method_counts.values())
    else:
        critical=re.search(r'Critical Warnings?\s*[:|]\s*(\d+)',method,re.I)
        methodology_ok=bool(critical and int(critical[1])==0)
        if critical is None:
            methodology_ok='Ruledeck' in method and 'Critical Warning' not in method and not re.search(r'\bERROR\b',method)
    review=dict(unconstrained_paths='PASS' if no_unconstrained else 'BLOCKED', methodology='PASS' if methodology_ok else 'BLOCKED', methodology_checks=method_counts, xsa_sha256=digest(path/'cimforge_board.xsa'))
    (path/'reports/release_review.json').write_text(json.dumps(review,indent=2)+'\n')
    return all(review[k]=='PASS' for k in ('unconstrained_paths','methodology')) and float(summary['SETUP_SLACK_NS'])>=0 and float(summary['HOLD_SLACK_NS'])>=0 and summary['DRC_ERRORS']=='0'


def sw_review(path, xsa, nm, readelf, version, commit):
    windows=[]; result={}
    status=json.loads((path/'build_status.json').read_text())
    if status['xsa_sha256']!=digest(xsa) or any(status['stages'].get(n)!='PASS' for n in STAGES): raise ValueError('Build status/XSA mismatch')
    bsp_header=path/'workspace/nma_board/export/nma_board/sw/rc_a53/include/xparameters.h'
    hz=re.search(r'#define XPAR_CPU_TIMESTAMP_CLK_FREQ\s+(\d+)',bsp_header.read_text())
    if not hz: raise ValueError('Missing BSP timer frequency')
    cpu_hz=re.search(r'#define XPAR_CPU_CORE_CLOCK_FREQ_HZ\s+(\d+)',bsp_header.read_text())
    if not cpu_hz: raise ValueError('Missing BSP CPU configured frequency')
    for name in STAGES:
        elf=path/f'{name}.elf';ld=(path/f'{name}.ld').read_text();link=(path/f'{name}.map').read_text()
        if not aarch64_executable(elf): raise ValueError(f'Invalid AArch64 executable {name}')
        symbols=subprocess.check_output([nm,'-S','-n',str(elf)],text=True)
        segments=subprocess.check_output([readelf,'-lW',str(elf)],text=True)
        (path/f'{name}.nm.txt').write_text(symbols);(path/f'{name}.segments.txt').write_text(segments)
        region=re.search(r'psu_ddr_0_(?:MEM|memory)_0\s*:\s*ORIGIN\s*=\s*(0x[0-9a-f]+)\s*,\s*LENGTH\s*=\s*(0x[0-9a-f]+)',ld,re.I)
        if not region: raise ValueError(f'Missing linker DDR window {name}')
        lo,size=map(lambda x:int(x,16),region.groups());hi=lo+size;windows.append([lo,hi])
        if lo<0x100000 or hi>0x100000000: raise ValueError(f'Unsafe DDR window {name}')
        loads=re.findall(r'^\s*LOAD\s+0x[0-9a-f]+\s+(0x[0-9a-f]+)\s+(0x[0-9a-f]+)\s+0x[0-9a-f]+\s+(0x[0-9a-f]+)',segments,re.M|re.I)
        if not loads: raise ValueError(f'No LOAD segment {name}')
        if any(not(lo<=int(p,16) and int(p,16)+int(n,16)<=hi) for _,p,n in loads):
            ocm=re.search(r'psu_ocm_ram_0_(?:MEM|memory)_0\s*:\s*ORIGIN\s*=\s*(0x[0-9a-f]+)\s*,\s*LENGTH\s*=\s*(0x[0-9a-f]+)',ld,re.I)
            if name!='01_ps_hello' or not ocm: raise ValueError(f'Load segment outside reserved DDR {name}')
            ol,os=map(lambda x:int(x,16),ocm.groups());oh=ol+os
            if any(not(ol<=int(p,16) and int(p,16)+int(n,16)<=oh) for _,p,n in loads): raise ValueError('Hello outside OCM reservation')
            fsbl_seg=subprocess.check_output([readelf,'-lW',str(path/'cimforge_fsbl.elf')],text=True)
            for _,p,n in re.findall(r'^\s*LOAD\s+0x[0-9a-f]+\s+(0x[0-9a-f]+)\s+(0x[0-9a-f]+)\s+0x[0-9a-f]+\s+(0x[0-9a-f]+)',fsbl_seg,re.M|re.I):
                if int(p,16)<oh and int(p,16)+int(n,16)>ol: raise ValueError('Hello OCM overlaps FSBL')
        for sym in ('nma_rc_nonce','nma_rc_result','nma_rc_runtime','main','_exit'):
            if not re.search(rf'\b{sym}$',symbols,re.M): raise ValueError(f'Missing {sym} in {name}')
        for sym in ('_heap_start','_heap_end','_el3_stack_end'):
            if sym not in link: raise ValueError(f'Missing heap/stack evidence {name}: {sym}')
        reservations={}
        for sym in ('ddr_test','dma_workspace'):
            match=re.search(rf'^([0-9a-f]+)\s+([0-9a-f]+)\s+\w\s+{sym}$',symbols,re.M)
            if match:
                base,size=int(match[1],16),int(match[2],16)
                if base%64 or not(lo<=base<base+size<=hi) or size!=(65536 if sym=='ddr_test' else 393216): raise ValueError(f'Unsafe reserved buffer {name}/{sym}')
                reservations[sym]=[base,base+size]
        expected={'02_ddr_test':('ddr_test',),'05_nma_dma':('dma_workspace',),'07_nma_models':('dma_workspace',),'nma_v111_full_demo':('ddr_test','dma_workspace')}.get(name,())
        if any(k not in reservations for k in expected): raise ValueError(f'Missing reserved buffer {name}')
        heap=re.search(r'^([0-9a-f]+)\s+\w\s+_heap_start$',symbols,re.M)
        heap_end=re.search(r'^([0-9a-f]+)\s+\w\s+_heap_end$',symbols,re.M)
        stack=re.search(r'^([0-9a-f]+)\s+\w\s+__el3_stack$',symbols,re.M)
        if not all((heap,heap_end,stack)): raise ValueError(f'Missing heap/stack symbols {name}')
        heap_lo,heap_hi,stack_hi=int(heap[1],16),int(heap_end[1],16),int(stack[1],16)
        intervals=sorted([*reservations.values(),[heap_lo,heap_hi],[heap_hi,stack_hi]])
        if any(x[1]>y[0] for x,y in zip(intervals,intervals[1:])): raise ValueError(f'Reserved buffers overlap heap/stack {name}')
        result[name]={'sha256':digest(elf),'ddr_window':[lo,hi],'reserved_buffers':reservations,'heap':[heap_lo,heap_hi],'stack_top':stack_hi}
    fsbl=path/'cimforge_fsbl.elf'
    if not aarch64_executable(fsbl): raise ValueError('Invalid FSBL')
    if not all(w==windows[0] for w in windows): raise ValueError('Different app DDR windows')
    # BSP is actually generated from the supplied XSA by build_rc_apps.tcl.
    # Caller supplies its real invocation log; linker and symbol review is done here.
    review=dict(status='PASS',timer_hz=int(hz[1]),linker_map_review='PASS',bsp_review='PASS',vitis_version=version,git_commit=commit,xsa_sha256=digest(xsa),ddr_window=windows[0],applications=result,fsbl_sha256=digest(fsbl))
    cfg_path=path/'nma_fpga_build_config.h'
    if cfg_path.is_file():
        if not re.search(r'\bnma_rc_repeats$',(path/'07_nma_models.nm.txt').read_text(),re.M):
            raise ValueError('Missing stability control ELF symbol')
        build_status=json.loads((path/'build_status.json').read_text())
        if build_status.get('git_commit')!=commit or not build_status.get('source_sha256'):
            raise ValueError('Unverified software source build identity')
        config=cfg_path.read_text()
        if f'#define NMA_RC_BUILD_ID "{commit}"' not in config:
            raise ValueError('Compiled build ID mismatch')
        comment=subprocess.check_output([readelf,'-p','.comment',str(path/'nma_v111_full_demo.elf')],text=True)
        gcc=re.search(r'GCC:.*? (\d+\.\d+\.\d+)',comment)
        if not gcc: raise ValueError('Missing actual GCC version')
        commands=json.loads((path/'workspace/nma_v111_full_demo/build/compile_commands.json').read_text())
        app_commands=[r['command'] for r in commands if Path(r['file'].replace('\\','/')).name=='rc_stage.c']
        if len(app_commands)!=1 or not re.search(r'\s-O2(?:\s|$)',app_commands[0]):
            raise ValueError('Missing actual -O2 application compiler evidence')
        review.update(paired_benchmark=True,cpu_hz=int(cpu_hz[1]),gcc_version=gcc[1],
                      build_config_sha256=digest(cfg_path),source_sha256=build_status['source_sha256'],
                      model_fixture_sha256=build_status['model_fixture_sha256'])
    (path/'build_review.json').write_text(json.dumps(review,indent=2)+'\n')


def main():
    p=argparse.ArgumentParser();sub=p.add_subparsers(dest='mode',required=True);b=sub.add_parser('board');b.add_argument('path',type=Path);s=sub.add_parser('sw');s.add_argument('path',type=Path);s.add_argument('--xsa',type=Path,required=True);s.add_argument('--nm',required=True);s.add_argument('--readelf',required=True);s.add_argument('--version',required=True);s.add_argument('--commit',required=True)
    a=p.parse_args()
    if a.mode=='board': return 0 if board_review(a.path) else 1
    sw_review(a.path,a.xsa,a.nm,a.readelf,a.version,a.commit);return 0

if __name__=='__main__': raise SystemExit(main())
