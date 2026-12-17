#!/usr/bin/env bash
# Run a single V1.9 GLS or RTL-reference test and enforce waiver policy.
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
gls_root="$repo/asic/gls"
mode="func"
test_name="g1_reset_csr"
seed="1"
period="2.5"
sdf_file=""
out_dir=""
max_cycles="300000"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)       mode="${2:?}"; shift 2 ;;
        --test)       test_name="${2:?}"; shift 2 ;;
        --seed)       seed="${2:?}"; shift 2 ;;
        --period)     period="${2:?}"; shift 2 ;;
        --sdf)        sdf_file="${2:?}"; shift 2 ;;
        --out-dir)    out_dir="${2:?}"; shift 2 ;;
        --max-cycles) max_cycles="${2:?}"; shift 2 ;;
        -h|--help)
            echo "Usage: run.sh --mode func|timing|rtl --test <name> [--seed <n>] [--period 2.5] [--sdf <path>] [--out-dir <dir>]"
            exit 0
            ;;
        *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
done

simv="$gls_root/work/$mode/simv"
[[ -x "$simv" ]] || { echo "Missing $simv; run compile.sh --mode $mode first" >&2; exit 2; }

if [[ -z "$out_dir" ]]; then
    out_dir="$gls_root/work/$mode/runs"
fi
mkdir -p "$out_dir"

tag="${test_name}_s${seed}"
log_file="$out_dir/${tag}.log"
trace_file="$out_dir/${tag}.trace"

args=(
    -no_save
    "+GLS_TEST=$test_name"
    "+GLS_SEED=$seed"
    "+ACLK_PERIOD_NS=$period"
    "+MAX_CYCLES=$max_cycles"
    "+TRACE_FILE=$trace_file"
)
if [[ -n "$sdf_file" ]]; then
    args+=("+SDF_FILE=$(readlink -f "$sdf_file")")
fi

timeout 90s "$simv" "${args[@]}" > "$log_file" 2>&1 || {
    echo "RUN_FAIL mode=$mode test=$test_name seed=$seed see $log_file" >&2
    tail -n 20 "$log_file" >&2
    exit 1
}

# Enforce never-waive checks
if ! grep -q "^GLS_PASS " "$log_file"; then
    echo "RUN_FAIL (no GLS_PASS) mode=$mode test=$test_name seed=$seed see $log_file" >&2
    exit 1
fi
if grep -qE "^(GLS_FAIL|GLS_XZ_ERROR|GLS_PROTO_ERROR|GLS_ICG_GLITCH)" "$log_file"; then
    echo "RUN_FAIL (checker error) mode=$mode test=$test_name seed=$seed see $log_file" >&2
    exit 1
fi
if grep -q "input CEB/CEBM unknown/high-Z" "$log_file"; then
    echo "RUN_FAIL (SRAM CEB unknown/high-Z) mode=$mode test=$test_name seed=$seed see $log_file" >&2
    exit 1
fi
# Strict SRAM wakeup warning check: only time 0.0 is waived
if grep "Invalid Wake Up Sequence" "$log_file" | grep -qv "at simulation time 0\.0$"; then
    echo "RUN_FAIL (SRAM warning at t>0) mode=$mode test=$test_name seed=$seed see $log_file" >&2
    exit 1
fi

echo "NMA_GLS_RUN mode=$mode test=$test_name seed=$seed status=PASS"
