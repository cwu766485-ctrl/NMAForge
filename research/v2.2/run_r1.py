"""Build the passive overlay and replay only the prescribed R1 matrix."""
import csv, difflib, json, re, subprocess, sys, os
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch

kit = Path(__file__).resolve().parent
root = kit.parents[1]
sys.path.insert(0, str(root/'dv/system/sw_validation/scripts'))
import run_sw_regress as runner

seed = 20261218
pairs = [('phase10',506), ('phase10',408)]
groups = [pairs, [('phase10',100*p+i) for p in [1,2,4,5] for i in range(6,10)
                  if ('phase10',100*p+i) not in pairs],
          [('phase21_budget',i) for i in [4,5,6,7,10,11]],
          [('phase21_gemm',i) for i in range(4)],
          [('phase10_scan',i) for i in range(6,12)],
          [('phase10_scan',i) for i in [0,2,4]]]
header = r'''
#include <stdint.h>
#include <stdio.h>
extern void nma_dpi_sv_get_cycles(uint64_t *);
static void r1_mark(const char *name, uintptr_t a, uintptr_t b, uintptr_t c) {
    uint64_t t;
    nma_dpi_sv_get_cycles(&t);
    printf("R1 %llu %s %llu %llu %llu\n", (unsigned long long)t, name,
        (unsigned long long)a,(unsigned long long)b,(unsigned long long)c);
}
static void r1_end(const char **name) { r1_mark(*name,0,0,0); }
'''
# Zero-time function scope observers. GCC cleanup runs on every return.
functions = {
    'dpi_read32_checked':'offset', 'dpi_write32_checked':'offset,val',
    'dpi_delay_ticks':'ticks','dpi_ddr_write':'addr,bytes','dpi_ddr_read':'addr,bytes',
    'submit_batch':'count','nma_wait':'','nma_wait_all':'','poll_dma_done':'',
    'nma_spad_alloc_bytes':'bytes','nma_spad_alloc_release':'mark',
    'nma_rt_stage_to_spad':'spad_addr,bytes,(uintptr_t)src',
    'nma_rt_read_from_spad':'spad_addr,bytes,(uintptr_t)dst',
    'gemm_optimized':'m,n,k','phase21_check_gemm':'k'}
def decorate(src):
    def entry(m):
        name=m[1]
        if name not in functions and not name.startswith('nma_op_'):
            return m[0]
        args=(functions.get(name,'') or '0').split(',')
        args+=['0']*(3-len(args))
        return m[0]+f'\n    const char *r1_name __attribute__((cleanup(r1_end))) = "-{name}";\n    r1_mark("+{name}",{",".join(args)});'
    data=re.sub(r'(?m)^(?:static )?(?:int|void|nma_status_t) (\w+)\([^;{{}}]*?\)\s*\{',entry,src)
    data=re.sub(r'(uint64_t layer_start = [^;]+;)',r'\1\n        r1_mark("layer",l+1,0,0);',data)
    data=re.sub(r'(rt->layer_ticks\[l\] = [^;]+;)',r'\1\n            r1_mark("layer",5,0,0);',data)
    for word in ['start','stop']:
        data=re.sub(r'(nma_dpi_sv_obs_'+word+r'\([^;]*\);)',r'\1\n    r1_mark("'+word+r'",0,0,0);',data)
    if data==src: return src
    return (header if 'cleanup(r1_end)' in data else header.split('static void r1_end')[0])+data

def build(out):
    sim=runner.SIM_DIR
    overlay=out/'overlay'
    overlay.mkdir()
    diffs=[]
    def copy(path,body):
        target=overlay/path.name
        target.write_text(body)
        diffs.extend(difflib.unified_diff(path.read_text().splitlines(True),body.splitlines(True),str(path),str(target)))
        return str(target)
    tb=sim.parent/'env/tb_nma_sw_validation.sv'
    newtb=copy(tb,tb.read_text().replace('endmodule',(kit/'probe.svh').read_text()+'\nendmodule'))
    fl=sim/'sw_validation.f'
    newfl=copy(fl,fl.read_text().replace('../env/'+tb.name,newtb))
    original=subprocess.run
    def launch(cmd,**kwargs):
        cmd[cmd.index('-f')+1]=newfl
        for i,item in enumerate(cmd):
            if item.endswith('.c'):
                path=Path(item)
                body=decorate(path.read_text())
                if body!=path.read_text(): cmd[i]=copy(path,body)
        (out/'overlay.diff').write_text(''.join(diffs))
        (out/'probe/compile_command.json').write_text(json.dumps(cmd,indent=2))
        return original(cmd,**kwargs)
    with patch.object(runner.subprocess,'run',launch):
        return runner.compile_sim(out/'probe',False,'asic_product',True)

def summary(path):
    log=path.read_text()
    tags='PHASE10_BASELINE PHASE10_LAYER_PASS PHASE10_RUNTIME PHASE11_OBS V21_POLICY SW_VAL_CHECKER_SUMMARY SW_VAL_MATRIX_TELEMETRY DMA_PREDICTOR_SUMMARY CLUSTER_TASK_LIFECYCLE'.split()
    return {tag:re.findall(r'\['+tag+r'\] ([^\n]+)',log) for tag in tags}

def replay(out):
    probe=out/'probe'
    simv=probe/'simv_sw_val'
    def run(case):
        gate,cid=case
        path=probe/f'{gate}_case{cid}'
        if (path/'result.json').exists():
            return json.loads((path/'result.json').read_text())
        if path.exists(): raise FileExistsError(path)
        result=runner.run_one(simv,probe,gate,cid,seed,False)
        (path/'result.json').write_text(json.dumps(result,indent=2))
        print(gate,cid,result[2],flush=True)
        return result
    # Short directed smoke, counted once.
    assert run(('phase21_gemm',0))[2]
    results=[]
    for i,group in enumerate(groups):
        with ThreadPoolExecutor(2) as pool:
            results.extend(pool.map(run,group))
        print('group',i,'failures',sum(not r[2] for r in results),'remaining',35-len(results),flush=True)
        (probe/'results.json').write_text(json.dumps(results,indent=2))
        if i==0:
            delta={}
            for gate,cid in pairs:
                name=f'{gate}_case{cid}/stdout.log'
                a,b=[summary(out/d/name) for d in ('clean','probe')]
                delta[cid]=[k for k in a if a[k]!=b[k]]
                assert a['PHASE10_BASELINE'] and not delta[cid],delta
            (out/'clean_probe.json').write_text(json.dumps(delta))
    assert all(row[2] for row in results)

if __name__=='__main__':
    out=Path(sys.argv[1]).resolve()
    os.chdir(root)
    out.mkdir(parents=True,exist_ok=True)
    if not (out/'clean').exists():
        subprocess.run([sys.executable,str(kit/'audit_history.py')],check=True)
        subprocess.run([sys.executable,str(Path(runner.__file__)), '--profile','asic_product','--long-task','--jobs','2','--out',str(out/'clean'),'--cases',*[f'{g}:{i}:{seed}' for g,i in pairs]],check=True)
    if not (out/'probe/simv_sw_val').exists():
        build(out)
    replay(out)
