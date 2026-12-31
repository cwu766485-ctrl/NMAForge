import csv
import json
import re
import statistics
import sys
from pathlib import Path

if not __debug__:
    raise RuntimeError("Evidence checks require Python assertions. Disable -O.")

p=Path(sys.argv[1])
run=json.loads((p/'run.json').read_text())
assert run['domain']=='Actual FPGA Measurement'
nonce=run['nonce']
lines=(p/'uart.log').read_text().splitlines()
start=f'RC_BEGIN stage=8 nonce={nonce}'
end=f'RC_END stage=8 nonce={nonce} result=0'
assert lines.count(start)==lines.count(end)==1 and lines.index(start)<lines.index(end)
assert f'RC_JTAG_PASS nonce={nonce}' in (p/'jtag.log').read_text().splitlines()
body=lines[lines.index(start):lines.index(end)+1]
assert not any('FAIL' in line or 'MISMATCH' in line for line in body)
info=f'INFER_INFO nonce={nonce} seed=20261218 timer_hz={run["timer_hz"]} pl_hz={run["pl_hz"]} warmups=5 repeats=30'
assert body.count(info)==1
models=['TinyGPT2','TinyViT']
modes=['A53_REF','A53_NEON','M3','M3_DIRECT']
layers=[]
samples=[]
for line in body:
    if line.startswith('INFER_LAYER '):
        _,model,mode,direct,result=line.split()
        direct=int(direct.removeprefix('direct='))
        assert result=='PASS' and (direct>0)==(mode=='M3_DIRECT')
        layers.append((model,mode,direct))
    if line.startswith('INFER_SAMPLE '):
        tag,got,model,mode,r,ticks,matrix,mac,rd,wr,direct,result=line.split()
        assert got==nonce and result=='PASS'
        r,ticks,matrix,mac,rd,wr,direct=map(int,(r,ticks,matrix,mac,rd,wr,direct))
        assert ticks>0 and (direct>0)==(mode=='M3_DIRECT')
        if mode.startswith('A53'):
            assert not any((matrix,mac,rd,wr))
        else:
            assert 0<mac<=matrix and rd and wr
            assert matrix*run['timer_hz']<=(ticks+1)*run['pl_hz']
        samples.append((model,mode,r,ticks,matrix,mac,rd,wr,direct))
assert [x[:2] for x in layers]==[(model,mode) for model in models for mode in modes]
assert [x[:3] for x in samples]==[(model,mode,r) for model in models for r in range(1,31) for mode in modes]
assert all(x[-1]==dict((r[:2],r[2]) for r in layers)[x[:2]] for x in samples)
with (p/'inference_samples.csv').open('w',newline='') as f:
    w=csv.writer(f)
    w.writerow(['model','mode','pair','ticks','matrix_busy_cycles','mac_active_cycles','dma_read_bytes','dma_write_bytes','direct_gemm_calls'])
    w.writerows(samples)
out={}
for model in models:
    table={}
    for mode in modes:
        rows=[x for x in samples if x[:2]==(model,mode)]
        ms=lambda x:x*1e3/run['timer_hz']
        table[mode]={'median_ms':ms(statistics.median(x[3] for x in rows)),
                     'p95_ms':ms(sorted(x[3] for x in rows)[28]),
                     'matrix_busy_ms':statistics.median(x[4] for x in rows)*1e3/run['pl_hz'],
                     'direct_gemm_calls':rows[0][-1]}
    times={mode:r['median_ms'] for mode,r in table.items()}
    out[model]={'modes':table,
                'ref_over_m3_direct':times['A53_REF']/times['M3_DIRECT'],
                'neon_over_m3_direct':times['A53_NEON']/times['M3_DIRECT'],
                'm3_over_m3_direct':times['M3']/times['M3_DIRECT']}
    print(model,times,out[model]['ref_over_m3_direct'],out[model]['neon_over_m3_direct'],out[model]['m3_over_m3_direct'],
          'direct calls', table['M3_DIRECT']['direct_gemm_calls'])
(p/'inference_summary.json').write_text(json.dumps(out,indent=2)+'\n')
