#!/usr/bin/env python3
"""Summarize the finite get_timing_paths sample without replacing Vivado totals."""
import argparse
import csv
import json
from pathlib import Path
import re


def module(pin):
    parts=pin.split('/')
    for name in ('mac_array_u','tensor_matrix_u','scratchpad_u','spad_subsystem_u','dma_u','command_processor_u','control_fabric_u','compute_cluster_u'):
        if name in parts:
            return name
    return '/'.join(parts[:-2]) or pin


def endpoint_kind(pin):
    leaf=re.sub(r'\[\d+\]$','',pin.rsplit('/',1)[-1])
    if re.match(r'^(ADDR|DI|DO|WE|EN)[A-Z0-9]*',leaf): return 'memory/'+leaf
    return leaf if leaf in ('D','CE','R','S','C') else leaf


def classify(path):
    unique={}
    with path.open(newline='') as file:
        for row in csv.DictReader(file,delimiter='\t'):
            slack=float(row['slack_ns'])
            if slack>=0: continue
            if row['end'] not in unique or slack<float(unique[row['end']]['slack_ns']):
                unique[row['end']]=row
    groups={}
    for row in unique.values():
        key=(module(row['start']),module(row['end']),endpoint_kind(row['end']))
        g=groups.setdefault(key,[]);g.append(float(row['slack_ns']))
    result=[dict(source=k[0],destination=k[1],endpoint=k[2],sample_unique_endpoints=len(v),worst_slack_ns=min(v),sample_negative_slack_sum_ns=round(sum(v),6)) for k,v in groups.items()]
    result.sort(key=lambda x:(x['sample_negative_slack_sum_ns'],x['worst_slack_ns']))
    return dict(sample_unique_endpoints=len(unique),groups=result[:5],worst20=sorted(unique.values(),key=lambda row:float(row['slack_ns']))[:20])


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('reports',type=Path);a=p.parse_args()
    print(json.dumps({'setup':classify(a.reports/'max_violations.tsv'),'hold':classify(a.reports/'min_violations.tsv'),
                      'scope':'Finite samples; use summary.rpt for authoritative endpoint totals and TNS/THS.'},indent=2))
