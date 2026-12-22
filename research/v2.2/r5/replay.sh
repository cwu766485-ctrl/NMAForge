#!/usr/bin/env bash
set -euo pipefail
bundle=$(cd "$(dirname "$0")" && pwd)
repo=$(realpath "$1")
export OUT=$(realpath -m "$2") WT="$(realpath -m "$2")/worktree" PYTHONDONTWRITEBYTECODE=1
mode=${3:-all}
test ! -e "$OUT"
mkdir "$OUT"
cp "$bundle/preflight_r4.py" "$bundle/REPORT_CN_base.md" "$OUT/"
bash "$bundle/research/v2.2/r5/restore_r4.sh" "$repo" "$OUT" "$bundle/R4_Feedback.zip"
cd "$WT"
cp -R "$bundle/research/v2.2/r5" research/v2.2/
K=research/v2.2/r5
export PYTHONPATH="$WT/$K" R5_R4_RAW="$bundle/r4_raw"
python3 "$K/replay_build.py" "$bundle" "$OUT" Hoff_probe Hoff_clean H_probe H_clean
python3 -u - <<'PY'
from run_r5 import *
o=Path(os.environ['OUT'])
assert all(stage(o,[(v,c,20261218,'phase10',k,False,b,f) for k in ('probe','clean') for v,b,f in ((0,'Hoff',False),(6,'Hoff',False),(6,'H',False),(6,'H',True)) for c in (506,507)]))
PY
# Preserve the verified R4 reference in this new replay directory.
export R5_R4_REF="$OUT/r4_protected_reference"
python3 - <<'PY_REF'
from pathlib import Path
import os, shutil
root=Path(os.environ['WT'])
ref=Path(os.environ['R5_R4_REF'])
for name in ('rtl','config','sw/golden','dv/system/sw_validation/checkers',
             'dv/uvm/env/model','dv/uvm/env/scoreboard','dv/uvm/tb/ai_accel_whitebox_bind.sv',
             'sw/models/nma_model_tiny_gpt2.c','sw/models/nma_model_tiny_vit.c',
             'dv/system/sw_validation/env/tb_nma_sw_validation.sv'):
    p=root/name
    if p.is_dir():
        shutil.copytree(p,ref/name)
    else:
        (ref/name).parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(p,ref/name)
PY_REF
# Recreate compile-stage software, then the final patch in the verified tree.
git apply --check "$bundle/r5_increment.patch"
git apply "$bundle/r5_increment.patch"
sha256sum -c "$bundle/r5_source.sha256"
make -C sw test BUILD_DIR=../../host_r5
gcc -std=c11 -O2 -Wall -Wextra -Werror -Isw/include sw/runtime/nma_layout.c "$K/test_pack5.c" -o "$OUT/test_pack5"
"$OUT/test_pack5"
# Rebuild the actual phase sources, including stage-local probe overlays.
python3 "$K/replay_build.py" "$bundle" "$OUT" R5_probe
if [[ "$mode" == all ]]; then
    python3 "$K/replay_build.py" "$bundle" "$OUT" R5V3_probe R5V3_clean R5S_clean R5off_clean R5T_probe R5W_probe R5N_probe
fi
python3 -u "$K/run_main.py"
if [[ "$mode" == main ]]; then git diff --check; exit 0; fi
mkdir "$OUT/module_src" "$OUT/module_replay"
cp "$OUT/r4_input/module_src/"*.v "$OUT/module_src/"
python3 research/v2.2/r4/math_vectors.py "$OUT/module_vectors"
vcs -full64 -sverilog -timescale=1ns/1ps -Mdir="$OUT/module_replay/csrc" -top tb_fusion \
    rtl/compute/common/ai_unsigned_divider.v rtl/compute/common/ai_integer_sqrt.v rtl/compute/sfu/ai_tensor_sfu_math.v \
    rtl/memory/ai_sram_1rw.v "$OUT/module_src/ai_tensor_sfu_stream.v" "$OUT/module_src/ai_tensor_sfu_core.v" \
    dv/block/compute/sfu/tb/tb_sfu_stream_equiv.sv research/v2.2/r4/tb_fusion.sv -o "$OUT/module_replay/simv" > "$OUT/module_compile.log" 2>&1
if [[ "$mode" == all ]]; then
    python3 -u "$K/run_follow.py"
    python3 "$K/mutation_r5.py"
    smoke_out="$OUT/smoke_replay"
    mkdir "$smoke_out"
    cp "$bundle/preflight_r4.py" "$smoke_out/"
    bash "$K/restore_r4.sh" "$repo" "$smoke_out" "$bundle/R4_Feedback.zip"
    (cd "$smoke_out/worktree"; git apply "$bundle/r5_increment.patch")
    export SMOKE_WT="$smoke_out/worktree"
    bash "$K/post_checks.sh"
    bash research/v2.2/r4/ooc.sh
    bash research/v2.2/r4/ooc_sta.sh
    bash "$K/ooc_fast.sh"
    bash "$K/ppa_path_audit.sh"
    bash "$K/top_ppa.sh"
fi
python3 -u "$K/audit_r5.py" "$OUT"
python3 "$K/compare_r5.py"
python3 "$K/matrix_profile.py"
python3 "$K/warm_trace.py"
python3 "$K/review_r4.py"
python3 "$K/r4_tile_lifecycle.py"
python3 "$K/protect_sources.py"
if [[ "$mode" == all ]]; then
    python3 "$K/top_ppa_summary.py"
    python3 "$K/generate_report.py"
fi
git diff --check
