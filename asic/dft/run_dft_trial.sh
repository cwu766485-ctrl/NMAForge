#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
source "${NMA_PRIVATE_ENV:-$repo/asic/private/env.sh}"

export NMA_REPO="$repo"
export NMA_DFT_OUT="${NMA_DFT_OUT:-$repo/asic/out/r25_dft_trial}"
export NMA_R17_DDC="${NMA_R17_DDC:-$repo/asic/out/r17_top_2p5ns_lec_friendly_cg/netlist/ai_accel_top.ddc}"
export NMA_DC_CORNER="${NMA_DC_CORNER:-SSM40}"

mkdir -p "$NMA_DFT_OUT/reports"
cd "$NMA_DFT_OUT"

timeout 300s dc_shell -f "$repo/asic/dft/dft_trial.tcl" < /dev/null > "$NMA_DFT_OUT/dc_dft.log" 2>&1
grep -E "^NMA_DFT_" "$NMA_DFT_OUT/dc_dft.log"

timeout 300s tmax -shell -nogui "$repo/asic/dft/tmax_atpg.tcl" < /dev/null > "$NMA_DFT_OUT/tmax_atpg.log" 2>&1
cat "$NMA_DFT_OUT/reports/tmax_atpg_summary.rpt"
echo "NMA_DFT_PASS out=$NMA_DFT_OUT"
