#!/usr/bin/env python3
"""Host-only comparison with V1.11. No git operations or writes to the source tree."""
from pathlib import Path
import argparse, csv, hashlib, io, os, re, subprocess, tempfile, sys
ROOT=Path(__file__).resolve().parent
EXPECTED='f30c2bb20e621157436632c6cd150b5d4b412f5315b2ae79c18139b276810a13'
HEADER='variant,model,seed,guarded,mode,total_cap_B,status,abs_peak_B,desc_exec,gemm_exec,gemm_acc,max_scalar_K,issued_macs,logical_old_C_B,host_in_B,host_out_B'
def repl(s,x,y,n=1):
    if s.count(x)!=n: raise ValueError(f'Expected {n} copies of {x!r}, found {s.count(x)}')
    return s.replace(x,y)
def variant(s):
    if hashlib.sha256(s.encode()).hexdigest()!=EXPECTED: raise ValueError('Unexpected matrix source. Use the pinned V1.11 snapshot.')
    s=repl(s,'int8_t sub[TILE_BYTES];','int8_t sub[16u * 256u];',2)
    pos=s.index('static nma_status_t gemm_optimized(')
    e=s.index('nma_status_t nma_op_int8_gemm_post(')
    body=s[pos:e]
    body=repl(body,'    uint32_t mt =', '''    /* Host experiment. Merge only complete, evenly divisible K segments. */
    extern unsigned int kcap, rolling;
    uint32_t step = kcap;
    while (step > 16u && k % step != 0u) step /= 2u;
    uint32_t slot_bytes = 16u * step;
    uint32_t mt =''')
    body=repl(body,'kt = (k + 15u) / 16u','kt = (k + step - 1u) / step')
    body=repl(body,'uint32_t c_slots = rt->mode == NMA_RT_M2 ? 1u : mt * nt;', '''uint32_t c_slots = rt->mode == NMA_RT_M2 ? 1u : mt * nt;
    if (rolling) {
        uint32_t live = rt->mode == NMA_RT_M4 ? 2u : 1u;
        if (c_slots > live) c_slots = live;
    }''')
    body=repl(body,'index * C_TILE_BYTES','(rolling ? slot : index) * C_TILE_BYTES',2)
    i=body.index('    if (mt > 64u'); j=body.index('    if (nma_spad_alloc_bytes',i)
    body=body[:i]+'''    /* Predict exactly these four allocations, without side effects. */
    if (mt>64u || nt>64u || kt>64u || rt->spad.fault ||
        rt->spad.generation != rt->dev->generation) return st;
    {
        uint32_t sizes[4]={a_slots*slot_bytes, b_resident_slots*slot_bytes,
                           c_slots*C_TILE_BYTES, TILE_BYTES};
        uint32_t objects=post ? 4u : 3u;
        uint64_t cursor=mark, guard=rt->spad.guards ? 4u : 0u;
        if (rt->spad.count > NMA_SPAD_MAX_OBJECTS-objects) return st;
        for(uint32_t obj=0;obj<objects;obj++){
            cursor=((cursor+guard+15u)&~UINT64_C(15))+sizes[obj]+guard;
            if(cursor>rt->spad.limit) return st;
        }
    }
'''+body[j:]
    body=re.sub(r'\b(a_slots|b_slots|b_resident_slots|kt) \* TILE_BYTES',r'\1 * slot_bytes',body)
    body=repl(body,'+ ki) * TILE_BYTES','+ ki) * slot_bytes',2)
    body=body.replace('ki * TILE_BYTES','ki * slot_bytes').replace('ki * 16u','ki * step')
    body=body.replace('k - ki * step < 16u ? k - ki * step : 16u','k - ki * step < step ? k - ki * step : step')
    if 'step < 16u' in body or 'ki * TILE_BYTES' in body: raise ValueError('Unexpected layout')
    return s[:pos]+body+s[e:]
def run(repo,output,sanitize=False):
    sw=repo/'sw'
    files=re.findall(r'[\w/]+\.c\b',(sw/'Makefile').read_text().split('XILINX_OBJ')[0])
    files.remove('operators/nma_ops_matrix.c'); files.remove('hal/mock/nma_hal_mock.c')
    orig=sw/'operators/nma_ops_matrix.c'
    mock=(sw/'hal/mock/nma_hal_mock.c').read_text()
    key='static void mock_exec_desc(nma_mock_ctx_t *c, const uint32_t d[16])\n{'
    mock=repl(mock,key,key+'\n    extern void probe_desc(const uint32_t *); probe_desc(d);')
    result=HEADER+'\n'
    with tempfile.TemporaryDirectory(prefix='nma_v2_') as tmp:
        td=Path(tmp)
        (td/'mock.c').write_text(mock); (td/'matrix.c').write_text(variant(orig.read_text()))
        for base in (True,False):
            flags=['-std=c11','-O2','-Wall','-Wextra','-Iinclude','-Ihal/mock']
            if base: flags+=['-DORIGINAL']
            if sanitize: flags+=['-O1','-g','-fno-omit-frame-pointer','-fsanitize=address','-no-pie']
            exe=td/'test'
            subprocess.run([os.environ.get('CC','gcc'),*flags,ROOT/'host_probe.c',*files,td/'mock.c',
                            orig if base else td/'matrix.c','-o',exe],check=True,cwd=sw)
            proc=subprocess.run([exe],stdout=subprocess.PIPE,text=True,check=True,cwd=td)
            result+=proc.stdout
    rows=list(csv.DictReader(io.StringIO(result)))
    if len(rows)!=1258 or any(x['status'] not in ('PASS','RANGE') for x in rows):
        raise ValueError(f'Unexpected output with {len(rows)} rows')
    output.parent.mkdir(parents=True,exist_ok=True)
    with output.open('x') as f: f.write(result)
    print(len(rows),'full model trials,',sum(x['status']=='PASS' for x in rows),'completed,',
          sum(x['status']=='RANGE' for x in rows),'budget rejections, all accounted for',file=sys.stderr)
if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__);a.add_argument('repo',type=Path)
    a.add_argument('output',type=Path);a.add_argument('--asan',action='store_true')
    args=a.parse_args()
    run(args.repo.resolve(),args.output.resolve(),args.asan)
