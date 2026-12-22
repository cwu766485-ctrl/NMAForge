#!/usr/bin/env bash
set -euo pipefail
export OUT WT PYTHONDONTWRITEBYTECODE=1
K="$WT/research/v2.2/r5"
cd "$WT"
PYTHONPATH="$K" python3 -u - <<'PY'
from run_r5 import *
o=Path(os.environ['OUT'])
negative=[]
for c,marker in [(8,'c[i]==ref[i]'),(16,'!memcmp(r,rr,sizeof(r))')]:
    assert not run(o,6,c,20261218,'r5_wide','probe',False,'R5N',True,0)
    key=f'R50_R5NF_6_COMBO_probe_r5_wide_{c}_20261218'
    f=sorted((o/'runs_r5'/key).glob('try*/result.json'))[-1]
    log=(f.parent/'stdout.log').read_text()
    assert '[R5_NEGATIVE_ARM]' in log and 'SW_VAL_FAIL' in log and marker in log,(key,marker)
    negative.append(dict(run=key,attempt=f.parent.name,expected_checker=marker,verdict='REJECTED_AS_EXPECTED'))
(o/'intentional_negative.json').write_text(json.dumps(negative,indent=2))
stage(o,[(6,5,20261218,'r5_fault','probe',False,'R5T',True,6)])
stage(o,[(6,c,20261218,'phase21_gemm','probe',False,'R5T',False,0) for c in (6,7)])
stage(o,[(6,c,20261218,'r5_weight_model','probe',False,'R5W',True,v) for v in (0,6) for c in (19,20,22,23)])
PY
make -C dv/block/compute/sfu/sim stream-equiv-regress act-modes-regress VCS="bash $WT/research/v2.2/r4/module_vcs.sh" EQUIV_OUT="$OUT/old_equiv" ACT_OUT="$OUT/old_act" PYTHON=python3 > "$OUT/old_sfu_regress.log" 2>&1
# The smoke generator runs only in the independently restored verification tree.
cd "${SMOKE_WT:-$OUT/replay_final2/worktree}/dv/subsystem/top_smoke/sim"
make ai_smoke AI_RANDOM_CASES=4 AI_SEED=20261218 SEED=20261218 > "$OUT/top_smoke.log" 2>&1
cp ai_accel_smoke.log "$OUT/top_smoke_run.log"
make ai_run AI_RANDOM_CASES=20 AI_SEED=20261218 SEED=20261218 > "$OUT/top_seeded.log" 2>&1
cp ai_accel_smoke.log "$OUT/top_seeded_run.log"
