#!/usr/bin/env bash
set -euo pipefail
export WT="$OUT/worktree"
source /home/ray/workspace/NMAForge/asic/private/env.sh
for mode in 0 1; do
 export FUSION=$mode PPA_RUN="$OUT/ppa_$mode"
 mkdir "$PPA_RUN" "$PPA_RUN/WORK" "$PPA_RUN/alib"
 (cd "$PPA_RUN" && /opt/Synopsys/syn/V-2023.12-SP1/bin/dc_shell -f "$WT/research/v2.2/r4/ooc.tcl" > dc.log 2>&1)
done
