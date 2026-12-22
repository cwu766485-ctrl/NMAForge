#!/usr/bin/env bash
set -euo pipefail
export WT="$OUT/worktree"
source /home/ray/workspace/NMAForge/asic/private/env.sh
for mode in 0 1; do
 export PPA_RUN="$OUT/ppa_$mode"
 export PPA_TOP=$(awk '/^module ai_tensor_sfu_core/{print $2;exit}' "$PPA_RUN/netlist.v")
 (cd "$PPA_RUN" && /opt/Synopsys/prime/V-2023.12-SP2/bin/pt_shell -f "$WT/research/v2.2/r4/ooc_sta.tcl" > pt.log 2>&1)
done
