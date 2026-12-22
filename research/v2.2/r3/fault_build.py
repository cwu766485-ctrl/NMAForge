from run_r3 import *
from unittest.mock import patch
out=Path(sys.argv[1])/(sys.argv[2] if len(sys.argv)>2 else 'fault_build')
out.mkdir(exist_ok=False)
overlay=out/'overlay';overlay.mkdir()
kit=Path(__file__).parent
sim=runner.SIM_DIR
files={
    'nma_sw_dpi_pkg.sv': (sim.parent/'dpi/nma_sw_dpi_pkg.sv').read_text().replace('endpackage',(kit/'fault_pkg.inc').read_text()+'\nendpackage'),
    'tb_nma_sw_validation.sv': (sim.parent/'env/tb_nma_sw_validation.sv').read_text().replace('endmodule',(kit/'fault_tb.inc').read_text()+'\nendmodule'),
    'sw_val_phase6_models.c':(sim.parent/'tests/c/sw_val_phase6_models.c').read_text()+(kit/('fault_v1.inc' if out.name=='fault_build' else 'fault.inc')).read_text(),
    'nma_sw_dpi_bridge.c':(sim.parent/'dpi/nma_sw_dpi_bridge.c').read_text().replace('void nma_sw_test_entry(','extern int sw_val_run_r3_fault(nma_dev_t *,uint32_t,uint32_t);\nvoid nma_sw_test_entry(').replace('    if (strcmp(test_name, "r3_sm") == 0) {','    if (strcmp(test_name,"r3_fault")==0)status=sw_val_run_r3_fault(&dev,seed,case_id);\n    else if (strcmp(test_name, "r3_sm") == 0) {')
}
for n,c in files.items():(overlay/n).write_text(c)
fl=(sim/'sw_validation.f').read_text()
for n in ['nma_sw_dpi_pkg.sv','tb_nma_sw_validation.sv']:
    fl=re.sub(r'[^\s]+/'+n,str(overlay/n),fl)
(overlay/'sw_validation.f').write_text(fl)
real=subprocess.run
def build(cmd,**kwargs):
    cmd[cmd.index('-f')+1]=str(overlay/'sw_validation.f')
    for i,x in enumerate(cmd):
        if Path(x).name in files:cmd[i]=str(overlay/Path(x).name)
    (out/'sim/compile_command.json').write_text(json.dumps(cmd))
    return real(cmd,**kwargs)
with patch.object(runner.subprocess,'run',build):runner.compile_sim(out/'sim',False,'asic_product',True)
