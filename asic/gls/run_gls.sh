#!/usr/bin/env bash
# Functional or optional-SDF gate-level simulation (GLS) for ai_accel_top.
# Invoked directly or via `asic/run.sh gls <run>`.
#
# Environment:
#   NMA_STD_VLG    Space-separated standard-cell Verilog models (from private/env.sh)
#   NMA_SRAM_VLG   Space-separated SRAM macro Verilog models (from private/env.sh)
#   NMA_GLS_SDF    Optional SDF file for timing-annotated GLS
#   NMA_PERIOD_NS  Clock period in ns (default: 2.5)
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
source "${NMA_PRIVATE_ENV:-$repo/asic/private/env.sh}"

run="${1:?usage: asic/gls/run_gls.sh <run_name>}"
out_root="${NMA_OUT_ROOT:-$repo/asic/out}"
out="$out_root/$run"
top="${NMA_TOP:-ai_accel_top}"
period="${NMA_PERIOD_NS:-2.5}"
netlist="$out/netlist/$top.v"

[[ -f $netlist ]] || { echo "No netlist $netlist" >&2; exit 2; }
for v in NMA_STD_VLG NMA_SRAM_VLG; do
    [[ -n ${!v:-} ]] || { echo "BLOCKED_ENV: $v is unset" >&2; exit 127; }
    for f in ${!v}; do [[ -f $f ]] || { echo "BLOCKED_ENV: $v: no file $f" >&2; exit 127; }; done
done

mode="func"
gls_dir="$out/gls/func"
vcs_timing=(+nospecify +notimingchecks +define+UNIT_DELAY)
sim_sdf=()
if [[ -n ${NMA_GLS_SDF:-} ]]; then
    [[ -f $NMA_GLS_SDF ]] || { echo "No SDF file $NMA_GLS_SDF" >&2; exit 2; }
    mode="sdf"
    gls_dir="$out/gls/sdf"
    vcs_timing=(+sdfverbose)
    sim_sdf=("+SDF_FILE=$(readlink -f "$NMA_GLS_SDF")")
fi

mkdir -p "$gls_dir"
cd "$gls_dir"

{
    echo "$netlist"
    for f in $NMA_STD_VLG $NMA_SRAM_VLG; do echo "$f"; done
    echo "$repo/dv/block/dma/env/axi_memory_model.sv"
    echo "$repo/asic/gls/tb_ai_accel_gls.sv"
} > gls.f

vcs -full64 -sverilog -timescale=1ns/1ps +define+VCS "${vcs_timing[@]}" \
    -f gls.f -top tb_ai_accel_gls -Mdir=csrc -o simv > compile.log 2>&1 \
    || { echo "GLS compile failed, see $gls_dir/compile.log" >&2; exit 1; }

./simv "+ACLK_PERIOD_NS=$period" "${sim_sdf[@]}" > sim.log 2>&1 \
    || { echo "GLS sim failed, see $gls_dir/sim.log" >&2; exit 1; }

grep -q "^GLS_PASS" sim.log || { echo "GLS did not pass, see $gls_dir/sim.log" >&2; exit 1; }
echo "NMA_GLS run=$run mode=$mode period_ns=$period result=PASS"
