from run_r4 import *
out=Path(os.environ['OUT'])
# Do not start additional full simulations until the previous stage's two slots are free.
while not all(list((out/'runs_r4'/f'HF_6_{q}_probe_phase21_budget_11_20261218').glob('try*/result.json')) for q in ('COMBO','EXT')):
    time.sleep(15)
while not (out/'CFV_clean/clean/simv_sw_val').exists():time.sleep(5)
stage(out,[(6,c,20261218,'r4_weight_model','clean',False,'CFV') for c in (0,3,1,4,2,5)])
