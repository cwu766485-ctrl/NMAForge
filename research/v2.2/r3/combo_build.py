from run_r3 import *
from unittest.mock import patch
kit=Path(__file__).parent
kind=sys.argv[2];out=Path(sys.argv[1])/(sys.argv[3] if len(sys.argv)>3 else 'combo_'+kind)
out.mkdir(exist_ok=False)
overlay=out/'sources';overlay.mkdir()
sim=runner.SIM_DIR
files={}
r1.functions.update(nma_ln_rows="rows,len,(uintptr_t)g",nma_r3_head="seq,dh,causal",nma_r3_softmax="rows,cols,causal")
sf=(root/'sw/operators/nma_ops_sfu.c').read_text().replace('#include <stdio.h>','#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>')
sf=sf.replace('static nma_status_t r3_rows(', (kit/'reuse.inc').read_text()+'\nstatic nma_status_t r3_rows(')
sf=sf.replace('        nma_status_t st=nma_spad_alloc_bytes(&rt->spad,rows*64,64,&list);','''        int reuse=rows==16&&r3_list.owner==rt&&r3_list.generation==rt->dev->generation;
        nma_status_t st=NMA_OK;
        if(reuse)list=r3_list.addr;
        else st=nma_spad_alloc_bytes(&rt->spad,rows*64,64,&list);''')
sf=sf.replace('        st=nma_rt_stage_to_spad(rt,d,list,rows*64);','''        int hit=reuse&&r3_list.valid&&!memcmp(r3_list.image,d,sizeof(d));
        if(!hit)st=nma_rt_stage_to_spad(rt,d,list,rows*64);
        if(st==NMA_OK&&reuse){memcpy(r3_list.image,d,sizeof(d));r3_list.valid=1;}
        printf("[R3_MACRO_LIST_USE] list=%u reused=%d\\n",list,hit);''')
sf=sf.replace('if(st==NMA_OK) nma_spad_alloc_release(&rt->spad,mark);','if(st==NMA_OK&&!reuse) nma_spad_alloc_release(&rt->spad,mark);')
files['nma_ops_sfu.c']=sf
for model,label,sc in [('gpt2','cleanup_spad','scatter_head_ctx'),('vit','cleanup','vit_scatter_head')]:
    name='nma_model_tiny_'+model+'.c'
    s=(root/'sw/models'/name).read_text()
    s=s.replace('        for (h = 0u; h < nh; ++h) {',f'''        extern nma_status_t nma_r3_list_begin(nma_rt_ctx_t *);
        extern nma_status_t nma_r3_list_end(nma_rt_ctx_t *);
        st=nma_r3_list_begin(rt);
        if(st!=NMA_OK)goto {label};
        for (h = 0u; h < nh; ++h) {{''',1)
    a=s.index('            '+sc+'(ctx_h, concat_i8,')
    b=s.index('        }',a)+len('        }')
    s=s[:b]+f'\n        st=nma_r3_list_end(rt);\n        if(st!=NMA_OK)goto {label};\n'+s[b:]
    # Clear only metadata when the owning model exits on failure; allocator
    # cleanup retains authority over the storage and quarantines faults.
    cleanup=label+':'
    assert cleanup in s
    s=s.replace(cleanup,cleanup+'\n    { extern void nma_r3_list_discard(nma_rt_ctx_t *); nma_r3_list_discard(rt); }',1)
    files[name]=s
name='sw_val_phase6_models.c';s=(sim.parent/'tests/c'/name).read_text()
files[name]=s.replace('if(nma_r3_strategy()==9)','if(nma_r3_strategy()==9||getenv("NMA_R3_EXT"))')
if '#include <stdlib.h>' not in files[name]:files[name]='#include <stdlib.h>\n'+files[name]
# R3 probe monitor contains the real head scope and original R1 probes.
if kind=='probe':
    for name in list(files):files[name]=decorate(files[name])
    # Instrument remaining C files just like study_probe.
    for f in (Path(sys.argv[1])/'study_probe/overlay').glob('*.c'):
        if f.name not in files:files[f.name]=f.read_text()
    tb=sim.parent/'env/tb_nma_sw_validation.sv'
    files[tb.name]=tb.read_text().replace('endmodule',(root/'research/v2.2/probe.svh').read_text()+'\nendmodule')
    fl=(sim/'sw_validation.f').read_text().replace('../env/'+tb.name,str(overlay/tb.name))
    (overlay/'sw_validation.f').write_text(fl)
for n,s in files.items():(overlay/n).write_text(s)
real=subprocess.run
def build(cmd,**kwargs):
    if kind=='probe':cmd[cmd.index('-f')+1]=str(overlay/'sw_validation.f')
    for i,x in enumerate(cmd):
        if Path(x).name in files:cmd[i]=str(overlay/Path(x).name)
    (out/kind/'compile_command.json').write_text(json.dumps(cmd))
    return real(cmd,**kwargs)
# decorate() needs R2 LN and head functions registered in the current process.
with patch.object(runner.subprocess,'run',build):runner.compile_sim(out/kind,False,'asic_product',True)
