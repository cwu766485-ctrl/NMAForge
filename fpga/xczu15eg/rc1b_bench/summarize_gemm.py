import csv,json,re,statistics,sys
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
expected_info=f'GEMM_INFO nonce={nonce} timer_hz={run["timer_hz"]} pl_hz={run["pl_hz"]} warmups=5 repeats=30'
assert body.count(expected_info)==1
modes=['A53_REF','A53_NEON','M3','DIRECT_DMA','RESIDENT']
shapes=[(16,256,64),(64,64,256),(96,96,384),(128,128,128)]
samples=[]
for line in body:
    if not line.startswith('GEMM_SAMPLE '): continue
    tag,got,m,n,k,mode,r,ticks,matrix,mac,rd,wr,result=line.split()
    assert got==nonce and result=='PASS'
    m,n,k,r,ticks,matrix,mac,rd,wr=map(int,(m,n,k,r,ticks,matrix,mac,rd,wr))
    assert ticks>0
    if mode.startswith('A53'): assert not any([matrix,mac,rd,wr])
    else:
        assert 0<mac<=matrix and matrix*run['timer_hz']<=(ticks+1)*run['pl_hz']
        assert mac*256==m*n*k
    if mode=='DIRECT_DMA': assert (rd,wr)==(m*k+k*n,m*n*4)
    if mode=='M3': assert rd>0 and wr==m*n*4
    if mode=='RESIDENT': assert rd==wr==0
    samples.append((m,n,k,mode,r,ticks,matrix,mac,rd,wr))
assert [v[:5] for v in samples]==[(*shape,mode,r) for shape in shapes for r in range(1,31) for mode in modes]
with (p/'gemm_samples.csv').open('w',newline='') as f:
    w=csv.writer(f);w.writerow(['m','n','k','mode','pair','ticks','matrix_busy','mac_active','dma_read_bytes','dma_write_bytes']);w.writerows(samples)
out={}
for shape in shapes:
    table={}
    for mode in modes:
        rows=[r for r in samples if r[:4]==(*shape,mode)]
        us=statistics.median(r[5] for r in rows)*1e6/run['timer_hz']
        matrix=statistics.median(r[6] for r in rows)*1e6/run['pl_hz']
        table[mode]={'median_us':us,'p95_us':sorted(r[5] for r in rows)[28]*1e6/run['timer_hz'],
                     'matrix_busy_us':matrix,'dma_read_bytes':sorted({r[8] for r in rows}),
                     'dma_write_bytes':sorted({r[9] for r in rows})}
    cpu=table['A53_NEON']['median_us']
    ref=table['A53_REF']['median_us']
    for mode in ('M3','DIRECT_DMA','RESIDENT'):
        table[mode]['ref_over_wall']=ref/table[mode]['median_us']
        table[mode]['neon_over_wall']=cpu/table[mode]['median_us']
        table[mode]['neon_over_matrix']=cpu/table[mode]['matrix_busy_us']
    out['x'.join(map(str,shape))]=table
(p/'gemm_summary.json').write_text(json.dumps(out,indent=2)+'\n')
for shape,table in out.items():
    print(shape, '  '.join(f"{mode} {values['median_us']:.2f} us" for mode,values in table.items()))
    print("NEON over wall  ", {mode: round(table[mode]['neon_over_wall'],3) for mode in modes[2:]})
    print("NEON over matrix", {mode: round(table[mode]['neon_over_matrix'],3) for mode in modes[2:]})
