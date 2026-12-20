"""Validate the full RC_SAMPLE protocol inside a nonce-validated UART section."""
import csv
import json
import re
import struct
import zlib
from speedup import analyze, MODES, MODELS, KERNELS

WORKLOADS = MODELS + KERNELS
MACS = dict(zip(WORKLOADS,(3538944,3343360,4096,65536,262144)))
INFO = re.compile(r'RC_PAIR_INFO nonce=([0-9a-f]{8}) build=([0-9a-f]{40}) seed=(\d+) pl_hz=(\d+) timer_hz=(\d+) cpu_hz=(\d+) cache=warm gcc=(\d+\.\d+\.\d+)')
SAMPLE = re.compile(r'RC_SAMPLE ([0-9a-f]{8}) (\S+) (\S+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) ([0-9a-f]{8}) PASS')


def expected_crc(root):
    out={model:f'{zlib.crc32((root/"models"/file).read_bytes()):08x}' for model,file in zip(MODELS,('gpt_logits.bin','vit_logits.bin'))}
    for work in KERNELS:
        m,n,k=map(int,work.removeprefix('GEMM_').split('x'))
        vals=[sum(((i*k+l)%15-7)*((l*n+j)%13-6) for l in range(k)) for i in range(m) for j in range(n)]
        out[work]=f'{zlib.crc32(struct.pack(f"<{len(vals)}i",*vals)):08x}'
    return out


def parse(section, nonce, manifest, expected, domain="BOARD"):
    infos=[INFO.fullmatch(line) for line in section if line.startswith('RC_PAIR_INFO')]
    if len(infos)!=1 or infos[0] is None:
        raise ValueError('missing or malformed paired benchmark metadata')
    got,build,seed,pl,timer,cpu,gcc=infos[0].groups()
    if (got!=nonce or build!=manifest['sw_git_commit'] or int(seed)!=20261218 or
        int(pl)!=manifest['actual_pl_hz'] or int(timer)!=manifest['timer_hz'] or
        int(cpu)!=manifest['cpu_hz'] or not min(int(pl),int(timer),int(cpu)) or gcc!=manifest['gcc_version']):
        raise ValueError('paired benchmark identity/frequency mismatch')
    validations=[line for line in section if line.startswith('RC_PAIR_VALIDATE')]
    want=[f'RC_PAIR_VALIDATE {w} {m} {expected[w]} PASS' for w in WORKLOADS for m in MODES]
    if validations!=want:
        raise ValueError('paired validation missing, duplicated or Golden mismatch')
    rows=[]
    for line in section:
        if not line.startswith('RC_SAMPLE'):
            continue
        match=SAMPLE.fullmatch(line)
        if not match:
            raise ValueError('malformed benchmark sample')
        got,w,mode,phase,pair,ticks,matrix,mac,dr,dw,useful,issued,fallback,crc=match.groups()
        phase,pair,ticks,matrix,mac,dr,dw,useful,issued,fallback=map(int,(phase,pair,ticks,matrix,mac,dr,dw,useful,issued,fallback))
        if got!=nonce or w not in WORKLOADS or mode not in MODES or crc!=expected.get(w) or useful!=MACS.get(w) or issued!=useful+(3072 if w=='TinyViT' and mode!='CPU' else 0) or fallback or ticks<=0:
            raise ValueError('benchmark nonce, Golden, MAC or fallback mismatch')
        if mode=='CPU' and any((matrix,mac,dr,dw)) or mode!='CPU' and not 0<mac<=matrix:
            raise ValueError('benchmark matrix counter mismatch')
        if mode=='M0' and any((dr,dw)) or mode=='M3' and not (dr and dw):
            raise ValueError('benchmark DMA counter mismatch')
        if mode!='CPU' and ticks*int(pl)>=(1<<32)*int(timer):
            raise ValueError('benchmark interval exceeds 32-bit PL counter range')
        if matrix*int(timer)>(ticks+1)*int(pl):
            raise ValueError('matrix busy exceeds measured wall interval')
        rows.append(dict(domain=domain,build_id=build,fixture=manifest.get('files',{}).get('models/model_fixture.h','seed20261218'),profile=manifest['profile'],pl_hz=pl,timer_hz=timer,
                         run_id=nonce,cpu_build=f'GCC {gcc} -O2',cache_policy='warm',model=w,mode=mode,phase=phase,pair=pair,
                         ticks=ticks,output_hash=crc,fallback=fallback,matrix_cycles=matrix,matrix_mac_cycles=mac,
                         dma_read_bytes=dr,dma_write_bytes=dw,useful_macs=useful,issued_shape_macs=issued,cpu_hz=cpu,**{'pass':1}))
    order=[(w,MODES[(run+slot)%3],0 if run==0 else 1 if run<=5 else 2,run if run<=5 else run-5)
           for w in WORKLOADS for run in range(36) for slot in range(3)]
    if [(r['model'],r['mode'],r['phase'],r['pair']) for r in rows]!=order:
        raise ValueError('missing, duplicated or out-of-order paired samples')
    return rows


def write_results(out, rows):
    def write(name, data):
        with (out/name).open('w',newline='') as f:
            writer=csv.DictWriter(f,fieldnames=list(data[0]))
            writer.writeheader();writer.writerows(data)
    write('all_samples.csv',rows)
    models=[r for r in rows if r['phase']==2 and r['model'] in MODELS]
    kernels=[r for r in rows if r['phase']==2 and r['model'] in KERNELS]
    write('paired_samples.csv',models);write('kernel.csv',kernels)
    summary=analyze(models);summary['kernels']=analyze(kernels,KERNELS)['models']
    summary['initial_post_validation_us']={work:{r['mode']:int(r['ticks'])*1e6/int(r['timer_hz']) for r in rows if r['model']==work and r['phase']==0} for work in WORKLOADS}
    (out/'paired_summary.json').write_text(json.dumps(summary,indent=2,allow_nan=False)+'\n')
