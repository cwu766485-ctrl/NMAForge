"""Statistics for verified paired measurements; synthetic fixtures stay synthetic."""
import argparse
import csv
import json
import math
import statistics
from pathlib import Path

MODES = ('CPU', 'M0', 'M3')
MODELS = ('TinyGPT2', 'TinyViT')
KERNELS = ('GEMM_16x16x16', 'GEMM_16x64x64', 'GEMM_16x256x64')


def distribution(values):
    return dict(median=statistics.median(values), p95=sorted(values)[math.ceil(.95*len(values))-1],
                min=min(values), max=max(values))


def analyze(rows, workloads=MODELS):
    groups = {}
    meta = set()
    for row in rows:
        key = tuple(str(row[k]).strip() for k in ('domain','build_id','fixture','profile','pl_hz','timer_hz','run_id','cpu_build','cache_policy'))
        if not all(key) or key[0] not in ('BOARD','SYNTHETIC') or min(int(key[4]),int(key[5])) <= 0:
            raise ValueError('invalid run metadata')
        meta.add(key)
        work, mode, pair = row['model'], row['mode'], int(row['pair'])
        if work not in workloads or mode not in MODES or pair < 1:
            raise ValueError('unexpected workload/mode/pair')
        if str(row['pass']) != '1' or str(row['fallback']) != '0' or int(row['ticks']) <= 0 or not row['output_hash']:
            raise ValueError('failed result, fallback, invalid ticks or hash')
        p = groups.setdefault(work,{}).setdefault(pair,{})
        if mode in p:
            raise ValueError('duplicate sample')
        p[mode] = row
    if len(meta) != 1 or set(groups) != set(workloads):
        raise ValueError('mixed run or incomplete workload set')
    key = next(iter(meta))
    result = dict(zip(('domain','build_id','fixture','profile','pl_hz','timer_hz','run_id','cpu_build','cache_policy'),key))
    result['pl_hz'], result['timer_hz'] = int(key[4]), int(key[5])
    result['models'] = {}
    for work, data in groups.items():
        if len(data) < 30 or set(data) != set(range(1,len(data)+1)):
            raise ValueError('require >=30 contiguous paired repeats')
        if any(set(p) != set(MODES) for p in data.values()) or len({r['output_hash'] for p in data.values() for r in p.values()}) != 1:
            raise ValueError('incomplete pairs or different outputs')
        stats = {m:distribution([int(p[m]['ticks'])*1e6/result['timer_hz'] for p in data.values()]) for m in MODES}
        med = {m:s['median'] for m,s in stats.items()}
        out = dict(N=len(data), time_us=stats, median_us=med, p95_us={m:s['p95'] for m,s in stats.items()},
                   CPU_over_M3=med['CPU']/med['M3'], CPU_over_M0=med['CPU']/med['M0'], M0_over_M3=med['M0']/med['M3'])
        if work in MODELS:
            out['throughput_per_second'] = {m:(16 if work=='TinyGPT2' else 1)*1e6/t for m,t in med.items()}
        else:
            engine = {m:distribution([int(p[m]['matrix_cycles'])*1e6/result['pl_hz'] for p in data.values()]) for m in ('M0','M3')}
            if any(s['min'] <= 0 for s in engine.values()):
                raise ValueError('missing matrix engine cycles')
            out['matrix_engine_busy_us'] = engine
            out['CPU_kernel_over_matrix_engine_busy'] = {m:med['CPU']/s['median'] for m,s in engine.items()}
        result['models'][work] = out
    return result


if __name__ == '__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('csv',type=Path)
    ap.add_argument('--kernels',action='store_true')
    a=ap.parse_args()
    with a.csv.open(encoding='utf-8-sig',newline='') as f:
        print(json.dumps(analyze(csv.DictReader(f), KERNELS if a.kernels else MODELS),indent=2,allow_nan=False))
