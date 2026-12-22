#!/usr/bin/env bash
set -euo pipefail
cd "$OUT/worktree"
K=research/v2.2/r4
while [[ ! -f "$OUT/winner_with_bridge.json" ]]; do sleep 10; done
while [[ ! -x "$OUT/H_clean/clean/simv_sw_val" ]]; do sleep 5; done
python -u "$K/analyze_r4.py" "$OUT" > "$OUT/analysis_before_h.log" 2>&1
python "$K/gate_b.py" "$OUT" > "$OUT/gate_b.log"
PYTHONPATH="$K" python -u "$K/run_h.py" > "$OUT/H_main.log" 2>&1
