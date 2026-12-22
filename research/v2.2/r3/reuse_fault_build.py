from run_r3 import *
from unittest.mock import patch
out=Path(sys.argv[1])/(sys.argv[2] if len(sys.argv)>2 else 'reuse_fault2')
out.mkdir(exist_ok=False)
overlay=out/'sources';overlay.mkdir()
base=Path(sys.argv[1])/'combo_recovery_probe/sources'
sim=runner.SIM_DIR
files={}
# Clean C path with the exact corrected helper (probe stamps are zero time).
for f in base.glob('*.c'):files[f.name]=f.read_text()
name='sw_val_phase6_models.c'
files[name]+=(Path(__file__).parent/('reuse_recovery_v1.inc' if out.name=='reuse_fault2' else 'reuse_recovery.inc')).read_text()
name='nma_sw_dpi_bridge.c'
files[name]=(sim.parent/'dpi'/name).read_text().replace('void nma_sw_test_entry(','extern int sw_val_run_r3_list_recover(nma_dev_t *,uint32_t);\nvoid nma_sw_test_entry(').replace('    if (strcmp(test_name, "r3_sm") == 0) {','    if(strcmp(test_name,"r3_list_recover")==0)status=sw_val_run_r3_list_recover(&dev,seed);\n    else if (strcmp(test_name, "r3_sm") == 0) {')
for name,data in files.items():(overlay/name).write_text(data)
real=subprocess.run
def build(cmd,**kwargs):
    for i,x in enumerate(cmd):
        if Path(x).name in files:cmd[i]=str(overlay/Path(x).name)
    (out/'sim/compile_command.json').write_text(json.dumps(cmd))
    return real(cmd,**kwargs)
with patch.object(runner.subprocess,'run',build):runner.compile_sim(out/'sim',False,'asic_product',True)
