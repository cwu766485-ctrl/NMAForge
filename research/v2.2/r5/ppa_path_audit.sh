#!/usr/bin/env bash
set -euo pipefail
source /home/ray/workspace/NMAForge/asic/private/env.sh
for mode in 0 1; do
 export PPA_RUN="$OUT/ppa_$mode"
 export PPA_TOP=$(awk '/^module ai_tensor_sfu_core/{print $2;exit}' "$PPA_RUN/netlist.v")
 for corner in SS125 FFM40; do
   export PPA_CORNER=$corner
   (cd "$PPA_RUN"; /opt/Synopsys/prime/V-2023.12-SP2/bin/pt_shell -f "$OUT/worktree/research/v2.2/r5/ppa_path_audit.tcl" > path_${corner}.log 2>&1)
 done
done
