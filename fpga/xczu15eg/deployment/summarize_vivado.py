#!/usr/bin/env python3
"""Extract measured fields from actual Vivado reports without defaulting missing metrics."""
import argparse
import json
from pathlib import Path
import re


def parse_timing(path):
    text=path.read_text(errors='replace')
    section=text.split('Design Timing Summary',1)[1] if 'Design Timing Summary' in text else ''
    lines=section.splitlines();header=None;values=None
    for line in lines:
        if 'WNS(ns)' in line:
            header=line;continue
        if header and re.match(r'^\s*[-+]?\d',line):
            values=line.split();break
    if values is None: raise ValueError(f'No timing summary data in {path}')
    hold='WHS(ns)' in header
    result=dict(setup_wns_ns=float(values[0]),setup_tns_ns=float(values[1]),setup_failing_endpoints=int(values[2]),setup_endpoints=int(values[3]))
    if hold: result.update(hold_whs_ns=float(values[4]),hold_ths_ns=float(values[5]),hold_failing_endpoints=int(values[6]),hold_endpoints=int(values[7]))
    if 'WPWS(ns)' in header: result.update(pulse_wns_ns=float(values[8]),pulse_tns_ns=float(values[9]),pulse_failing_endpoints=int(values[10]))
    for key in ('no_clock','unconstrained_internal_endpoints','no_input_delay','no_output_delay'):
        found=re.search(rf'\b{key}\s*\(\s*(\d+)\s*\)',text)
        if found: result[key]=int(found[1])
    for key,label in [('worst_source','Source'),('worst_destination','Destination'),('data_path_delay_ns','Data Path Delay')]:
        found=re.search(rf'^\s*{label}:\s*(.+)$',text,re.M)
        if found: result[key]=found[1].strip()
    return result


def parse_util(path):
    text=path.read_text(errors='replace');r={}
    for key,label in [('luts',r'CLB LUTs\*?'),('registers','CLB Registers'),('bram_tiles','Block RAM Tile'),('dsp','DSPs')]:
        match=re.search(rf'\|\s*{label}\s*\|\s*([\d,]+(?:\.\d+)?)',text)
        if match:r[key]=float(match[1].replace(',','')) if '.' in match[1] else int(match[1].replace(',',''))
    if not r:
        # The board script emits hierarchical utilization, with the total
        # appearing in the row whose Module column is (top).
        for line in text.splitlines():
            cells=[cell.strip() for cell in line.strip().strip('|').split('|')]
            if len(cells)==11 and cells[1]=='(top)':
                luts, _, _, _, regs, ramb36, ramb18, _, dsp=(int(v.replace(',','')) for v in cells[2:])
                r=dict(luts=luts,registers=regs,bram_tiles=ramb36+ramb18/2,dsp=dsp)
                break
    return r


def summarize(path):
    out={}
    for name in ('synth','routed'):
        t=path/f'timing_{name}.rpt';u=path/f'utilization_{name}.rpt'
        if t.exists(): out[f'{name}_timing']=parse_timing(t)
        if u.exists(): out[f'{name}_utilization']=parse_util(u)
    power=path/'power_routed.rpt'
    if power.exists():
        match=re.search(r'\|\s*Total On-Chip Power \(W\)\s*\|\s*([\d.]+)',power.read_text(errors='replace'))
        if match: out['vivado_estimated_total_on_chip_power_w']=float(match[1])
    t=out.get('routed_timing',{})
    out['status']='PASS' if 'hold_whs_ns' in t and min(t['setup_wns_ns'],t['hold_whs_ns'])>=0 else 'FAIL' if t else 'NOT RUN'
    return out

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('reports',type=Path);a=p.parse_args();print(json.dumps(summarize(a.reports),indent=2))
