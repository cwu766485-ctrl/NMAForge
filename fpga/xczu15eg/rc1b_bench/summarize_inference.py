import csv
import hashlib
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
phase13=run.get('experiment')=='phase13'
assert phase13 or 'experiment' not in run
nonce=run['nonce']
assert re.fullmatch('[0-9a-f]{8}',nonce)
assert run['timer_hz']==33333000 and run['pl_hz']==74999252
assert run['reference_profile']=='zu15eg_bringup_128k'
assert run['xsa_sha256']=='0b23e4fd6bd2aaf1091832d15a4d2c1dbef913641303e4fa46d223546707e3de'
assert re.fullmatch('[0-9a-f]{64}',run['elf_sha256'])
if phase13:
    provenance=(p/'build_status.json').read_bytes()
    assert hashlib.sha256(provenance).hexdigest()==run['build_status_sha256']
    build=json.loads(provenance)
    assert build['experiment']=='phase13' and build['stages']=={'nma_v111_full_demo':'PASS'}
    assert all(build[key]==run[key] for key in ('elf_sha256','xsa_sha256'))
    assert build['fixture_sha256']=='e03a2cbe9a26fa2313ae66071910fd39c3e335241acc65231f86d16866e87a4d'
lines=(p/'uart.log').read_text().splitlines()
start=f'RC_BEGIN stage=8 nonce={nonce}'
end=f'RC_END stage=8 nonce={nonce} result=0'
assert lines.count(start)==lines.count(end)==1 and lines.index(start)<lines.index(end)
jtag=(p/'jtag.log').read_text().splitlines()
assert jtag.count(f'RC_JTAG_PASS nonce={nonce}')==1
assert not any('RC_JTAG_FAIL' in line for line in jtag)
body=lines[lines.index(start):lines.index(end)+1]
assert not any(re.search('FAIL|MISMATCH|ERROR|FATAL',line) for line in body)
assert body.count('RC_PROBE version=1000000a spad=131072 cnm=0 timer_hz=33333000 pl_config_hz=74999252')==1
assert sum(line.startswith(('RC_BEGIN ', 'RC_END ', 'RC_PROBE ', 'INFER_INFO ')) for line in body)==4
info=f'INFER_INFO nonce={nonce} seed=20261218 timer_hz={run["timer_hz"]} pl_hz={run["pl_hz"]} warmups=5 repeats=30'
assert body.count(info)==1
models=['TinyGPT2','TinyViT']
modes=['A53_REF','A53_NEON','M3','M3_DIRECT']
if phase13:
    modes+=['LN','LN_SM','FFN','ATTENTION','PREPACK']
prepare={}
layers=[]
samples=[]
for line in body:
    if line.startswith('PREPACK_TICKS '):
        _,got,model,ticks=line.split()
        assert phase13 and got==nonce and int(ticks)>0 and model not in prepare
        assert model==models[len(prepare)] and len(layers)==len(prepare)*len(modes)
        prepare[model]=int(ticks)
    if line.startswith('INFER_LAYER '):
        _,model,mode,direct,result=line.split()
        assert direct.startswith('direct=')
        direct=int(direct[7:])
        assert result=='PASS' and direct==(57 if mode in modes[3:] else 0)
        layers.append((model,mode,direct))
    if line.startswith('INFER_SAMPLE '):
        tag,got,model,mode,r,ticks,matrix,mac,rd,wr,direct,result=line.split()
        assert got==nonce and result=='PASS'
        r,ticks,matrix,mac,rd,wr,direct=map(int,(r,ticks,matrix,mac,rd,wr,direct))
        assert ticks>0 and direct==(57 if mode in modes[3:] else 0)
        if mode.startswith('A53'):
            assert not any((matrix,mac,rd,wr))
        else:
            assert 0<mac<=matrix and rd>0 and wr>0
            assert matrix*run['timer_hz']<=(ticks+1)*run['pl_hz']
        samples.append((model,mode,r,ticks,matrix,mac,rd,wr,direct))
assert list(prepare)==(models if phase13 else [])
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
    if phase13:
        out[model]['prepack_setup_ticks']=prepare[model]
        out[model]['prepack_setup_ms']=ms(prepare[model])
        for mode,stats in table.items():
            measured=[x[3] for x in samples if x[:2]==(model,mode)]
            stats.update(min_ms=ms(min(measured)),max_ms=ms(max(measured)),
                         neon_over_mode=times['A53_NEON']/times[mode],
                         direct_over_mode=times['M3_DIRECT']/times[mode])
        print(model,'NEON / PREPACK',table['PREPACK']['neon_over_mode'],
              'DIRECT / PREPACK',table['PREPACK']['direct_over_mode'],
              'setup_ms',ms(prepare[model]))
    print(model,times,out[model]['ref_over_m3_direct'],out[model]['neon_over_m3_direct'],out[model]['m3_over_m3_direct'],
          'direct calls', table['M3_DIRECT']['direct_gemm_calls'])
(p/'inference_summary.json').write_text(json.dumps(out,indent=2)+'\n')
