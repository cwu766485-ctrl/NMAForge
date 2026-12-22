from run_r5 import *
o=Path(os.environ['OUT'])
# Directed tests before any main candidate timing.
assert all(stage(o,[(6,c,20261218,'r5_wide','probe',False,'R5',True,0) for c in range(8)]))
for v in range(7):
    assert all(stage(o,[(6,c,20261218,'phase10','probe',False,'R5',True,v) for c in (506,507)]))
