#!/usr/bin/env bash
set -euo pipefail
cd "$WT"
make -C dv/block/compute/sfu/sim stream-equiv-regress act-modes-regress VCS="bash $WT/research/v2.2/r4/module_vcs.sh" EQUIV_OUT="$OUT/old_equiv_retry" ACT_OUT="$OUT/old_act_retry" PYTHON=python3 > "$OUT/old_sfu_regress_retry.log" 2>&1
cd "$OUT/replay_final2/worktree/dv/subsystem/top_smoke/sim"
make ai_smoke AI_RANDOM_CASES=4 AI_SEED=20261218 SEED=20261218 > "$OUT/top_smoke.log" 2>&1
cp ai_accel_smoke.log "$OUT/top_smoke_run.log"
make ai_run AI_RANDOM_CASES=20 AI_SEED=20261218 SEED=20261218 > "$OUT/top_seeded.log" 2>&1
cp ai_accel_smoke.log "$OUT/top_seeded_run.log"
echo REGRESS_FINISHED
