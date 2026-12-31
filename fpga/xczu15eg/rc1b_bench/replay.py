"""Recompute statistics from archived board samples. Does not access hardware."""
import csv
import hashlib
import json
from pathlib import Path
from statistics import median

data = Path(__file__).resolve().parents[3]/'docs/benchmark/rc1b_20261230'
if not __debug__:
    raise RuntimeError('Disable Python -O to enable evidence checks')
for line in (data/'SHA256SUMS').read_text().splitlines():
    digest, name = line.split()
    assert hashlib.sha256((data/name).read_text().encode()).hexdigest() == digest, name
runs = json.loads((data/'runs.json').read_text())
for meta in runs.values():
    assert meta['domain'] == 'Actual FPGA Measurement'
    assert (meta['timer_hz'], meta['pl_hz']) == (33333000, 74999252)


def rows(name):
    with (data/(name+'.csv')).open(newline='') as file:
        return list(csv.DictReader(file))


def report(samples, key, workloads, modes, target, reference, units=1000):
    assert len(samples) == 30 * len(workloads) * len(modes)
    for work in workloads:
        times = {}
        for mode in modes:
            group = [r for r in samples if key(r) == work and r['mode'] == mode]
            assert sorted(int(r['pair']) for r in group) == list(range(1, 31))
            ticks = sorted(int(r['ticks']) for r in group)
            assert ticks[0] > 0
            times[mode] = median(ticks) * units / 33333000
            print(work, mode, 'median %.4f p95 %.4f' % (times[mode], ticks[28]*units/33333000))
        print(work, reference+'/'+target, '%.4fx' % (times[reference]/times[target]))


models = ['TinyGPT2', 'TinyViT']
base = rows('baseline')
assert len(base) == 540
for r in base:
    assert (r['domain'], r['fallback'], r['pass'], r['timer_hz']) == ('BOARD', '0', '1', '33333000')
print('RC1b wall time (ms)')
report([r for r in base if r['phase'] == '2'], lambda r: r['model'],
       models+['GEMM_16x16x16','GEMM_16x64x64','GEMM_16x256x64'], ['CPU','M0','M3'], 'M3','CPU')
for name in ('gemm1', 'gemm2'):
    print(name, 'wall time (us)')
    report(rows(name), lambda r: 'x'.join(r[k] for k in 'mnk'),
           ['16x256x64','64x64x256','96x96x384','128x128x128'],
           ['A53_REF','A53_NEON','M3','DIRECT_DMA','RESIDENT'], 'DIRECT_DMA', 'A53_NEON', 1000000)
for name in ('inference', 'profile'):
    print(name, 'wall time (ms)')
    report(rows(name), lambda r: r['model'], models, ['A53_REF','A53_NEON','M3','M3_DIRECT'],
           'M3_DIRECT', 'A53_NEON')


def identity(r):
    return r['model'], r['mode'], int(r['pair'])


timed = {identity(r): int(r['ticks']) for r in rows('profile') if r['mode'].startswith('M3')}
scopes = rows('profile_scopes')
assert len(scopes) == len(timed) == 120 and {identity(r) for r in scopes} == set(timed)
fields = ('move_ticks', 'submit_ticks', 'wait_ticks', 'outside_ticks')
for r in scopes:
    assert sum(int(r[k]) for k in fields) == int(r['total_ticks']) == timed[identity(r)]
for model in models:
    for mode in ('M3', 'M3_DIRECT'):
        group = [r for r in scopes if identity(r)[:2] == (model, mode)]
        print(model, mode, 'median scopes (ms)',
              {k: round(median(int(r[k]) for r in group)*1000/33333000, 4) for k in fields})
