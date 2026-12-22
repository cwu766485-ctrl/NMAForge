#!/usr/bin/env bash
set -euo pipefail
bundle=$(cd "$(dirname "$0")" && pwd)
repo=$(git -C "${1:-.}" rev-parse --show-toplevel)
base=$(realpath "${2:-/tmp}")
out=$(mktemp -d "$base/v22_r3_XXXXXXXX")
export OUT="$out" PYTHONDONTWRITEBYTECODE=1
echo "OUT=$OUT"
(cd "$bundle" && sha256sum -c contents.sha256 >/dev/null)
python3 "$bundle/preflight.py" "$bundle/R2_Feedback.zip" "$OUT/r2_input"
git -C "$repo" worktree add --detach "$OUT/worktree" b6b5ec8276981c627ea4b1c92346a111a5e0d245
cd "$OUT/worktree"
git apply --check "$OUT/r2_input/study.patch"
git apply "$OUT/r2_input/study.patch"
mkdir -p research
cp -R "$OUT/r2_input/research/v2.2" research/
sha256sum -c "$OUT/r2_input/source.sha256" > "$OUT/r2_source_check.log"
bash research/v2.2/r2/host.sh "$OUT"
for b in probe clean;do python3 research/v2.2/r2/run_r2.py "$OUT" "$b";done
PYTHONPATH=research/v2.2/r2 python3 - <<'PY'
from run_r2 import *
from reduce import cache
out=Path(os.environ['OUT'])
for b in ('probe','clean'):
    with ThreadPoolExecutor(2) as p:assert all(p.map(lambda c:execute(out,task(4,c,b=b)),[506,507]))
for c in [506,507]:cache(out,task(4,c))
PY
git apply --check "$bundle/r3a.patch"
git apply "$bundle/r3a.patch"
cp -R "$bundle/research/v2.2/r3" research/v2.2/
sha256sum -c "$bundle/source.sha256" > "$OUT/source_check.log"
K=research/v2.2/r3
make -C sw test BUILD_DIR=../../host_r3
(cd sw; gcc -std=c11 -g -O1 -Wall -Wextra -Werror -Iinclude -Ihal/mock ../"$K"/host_r3.c driver/nma_driver.c golden/nma_golden.c hal/mock/nma_hal_mock.c runtime/*.c operators/nma_ops_sfu.c operators/nma_ops_matrix.c -o "$OUT/host_r3/softmax_test")
valgrind --error-exitcode=41 --leak-check=full "$OUT/host_r3/softmax_test"
for b in probe clean;do python3 "$K/run_r3.py" "$OUT" build "$b";done
PYTHONPATH="$K" python3 - <<'PY'
from run_r3 import *
out=Path(os.environ['OUT'])
stage(out,[(7,0,20261218,'r3_sm')])
PY
python3 "$K/run_r3.py" "$OUT" run
python3 "$K/combo_build_v1.py" "$OUT" probe
python3 - "$OUT" <<'PY2'
import json,sys
from pathlib import Path
(Path(sys.argv[1])/'expected_combo.json').write_text(json.dumps([['probe',v,c,20261218,'phase10'] for v in [10,11] for c in [506,507]]))
PY2
python3 "$K/combo_run.py" "$OUT" probe
python3 "$K/choose_combo.py" "$OUT"
python3 "$K/fault_build.py" "$OUT"
python3 "$K/fault_run.py" "$OUT"
python3 "$K/fault_build.py" "$OUT" fault_build2
python3 "$K/fault_run.py" "$OUT" fault_build2
python3 "$K/combo_build.py" "$OUT" probe combo_recovery_probe
python3 "$K/combo_build.py" "$OUT" clean combo_recovery_clean
python3 "$K/reuse_fault_build.py" "$OUT" reuse_fault3
for b in probe clean fault;do python3 "$K/recovery_run.py" "$OUT" "$b";done
python3 "$K/analyze.py" "$OUT"
python3 "$K/audit_final.py" "$OUT"
python3 "$K/report.py" "$OUT"
python3 "$K/decision.py" "$OUT"
git diff --check
git diff --exit-code HEAD -- rtl sw/golden dv/uvm dv/system/sw_validation/checkers
echo "DONE $OUT"
