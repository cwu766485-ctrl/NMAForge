#!/usr/bin/env bash
set -euo pipefail
source /home/ray/workspace/NMAForge/asic/private/env.sh
export NMA_REPO="$OUT/worktree" NMA_TOP=ai_accel_top NMA_DC_CORNER=SS125 NMA_STAGE=compile NMA_CORES=2
export NMA_PARAMS='ENABLE_CNM=0,ENABLE_MATRIX_B_CACHE=0,DMA_MAX_BURST_BEATS=32,SPAD_WORDS_PER_BANK=32768'
export NMA_CLK=aclk NMA_RST=aresetn NMA_PERIOD_NS=4.0 NMA_CLOCK_GATING=0 NMA_COMPILE_OPTS=-no_autoungroup
export NMA_SDC="$NMA_REPO/asic/syn/sdc/ai_accel_top.sdc"
for mode in 0 1; do
  export FUSION=$mode NMA_OUT="$OUT/top_ppa_$mode" NMA_ALIB="$OUT/top_alib"
  mkdir -p "$NMA_OUT" "$NMA_ALIB"
  (cd "$NMA_OUT"; /opt/Synopsys/syn/V-2023.12-SP1/bin/dc_shell -f "$NMA_REPO/research/v2.2/r5/top_dc.tcl" > dc.log 2>&1)
  export PPA_RUN="$NMA_OUT" PPA_TOP=ai_accel_top
  (cd "$PPA_RUN"; /opt/Synopsys/prime/V-2023.12-SP2/bin/pt_shell -f "$NMA_REPO/research/v2.2/r5/top_pt.tcl" > pt.log 2>&1)
  (cd "$PPA_RUN"; /opt/Synopsys/prime/V-2023.12-SP2/bin/pt_shell -f "$NMA_REPO/research/v2.2/r5/top_pt_fast.tcl" > pt_fast.log 2>&1)
done
