#!/usr/bin/env bash
set -euo pipefail
source /home/ray/workspace/NMAForge/asic/private/env.sh
for mode in 0 1; do
    export PPA_RUN="$OUT/ppa_$mode"
    while [[ ! -f "$PPA_RUN/pt_qor.rpt" ]]; do sleep 20; done
    export PPA_TOP=$(awk '/^module ai_tensor_sfu_core/{print $2;exit}' "$PPA_RUN/netlist.v")
    (cd "$PPA_RUN"; /opt/Synopsys/prime/V-2023.12-SP2/bin/pt_shell -f "$OUT/worktree/research/v2.2/r5/ooc_fast.tcl" > pt_fast.log 2>&1)
done
