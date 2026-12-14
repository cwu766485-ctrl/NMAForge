#!/usr/bin/env bash
# End-to-end ASIC SAIF capture + PrimePower runner across workloads and DC runs.
# Usage:
#   asic/power/run_workloads.sh <dc_run> [dc_run2 ...]
#
# Environment variables:
#   NMA_WORKLOADS      Space-separated list (default: "qdma decode deit")
#   NMA_PERIOD_NS      Clock period in ns (default: 2.5)
#   NMA_POWER_CORNERS  PrimePower corners (default: "TT25")
#   NMA_REUSE_SAIF     1 to reuse existing SAIF files under asic/out/saif/ (default: 0)
#   NMA_DECODE_DIR     Existing compiled decode program dir (program.memh, ddr.memh);
#                      if unset, generated via sw/compiler/decode_stream_bench.py
#   NMA_DEIT_DIR       Existing compiled DeiT program dir (program.memh, ddr.memh);
#                      or set NMA_DEIT_CKPT and NMA_DEIT_VAL_DIR to compile on the fly
#   NMA_PYTHON         Python 3.8+ binary for compiler scripts (default: python3)
#   NMA_DRY_RUN        1 to print commands without executing (default: 0)
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
if [[ $# -lt 1 ]]; then
    echo "usage: asic/power/run_workloads.sh <dc_run> [dc_run2 ...]" >&2
    exit 2
fi

workloads="${NMA_WORKLOADS:-qdma decode deit}"
period="${NMA_PERIOD_NS:-2.5}"
corners="${NMA_POWER_CORNERS:-TT25}"
reuse_saif="${NMA_REUSE_SAIF:-0}"
dry_run="${NMA_DRY_RUN:-0}"
py="${NMA_PYTHON:-python3}"
out_root="${NMA_OUT_ROOT:-$repo/asic/out}"
prog_root="$out_root/workloads"
saif_root="$out_root/saif"

run_cmd() {
    if [[ $dry_run == 1 ]]; then
        echo "[DRY_RUN] $*"
    else
        "$@"
    fi
}

declare -A saif_files
for wl in $workloads; do
    saif_run="${wl}_asic"
    saif_path="$saif_root/$saif_run/$saif_run.saif"
    if [[ $reuse_saif == 1 && -s $saif_path ]]; then
        echo "[run_workloads] reusing $saif_path"
        saif_files["$wl"]="$saif_path"
        continue
    fi

    case "$wl" in
        qdma)
            run_cmd env ACLK_PERIOD_NS="$period" "$repo/asic/power/saif_sim.sh" qdma "$saif_run"
            ;;
        decode)
            dec_dir="${NMA_DECODE_DIR:-$prog_root/decode_stream}"
            if [[ ! -s $dec_dir/program.memh || ! -s $dec_dir/ddr.memh ]]; then
                run_cmd mkdir -p "$dec_dir"
                run_cmd "$py" "$repo/sw/compiler/decode_stream_bench.py" --out "$dec_dir"
            fi
            run_cmd env ACLK_PERIOD_NS="$period" NMA_COMPILED_DIR="$dec_dir" \
                NMA_COMPILED_AXI_WORDS="${NMA_DECODE_AXI_WORDS:-2097152}" \
                "$repo/asic/power/saif_sim.sh" compiled "$saif_run"
            ;;
        deit)
            deit_dir="${NMA_DEIT_DIR:-$prog_root/deit_layer1}"
            if [[ ! -s $deit_dir/program.memh || ! -s $deit_dir/ddr.memh ]]; then
                if [[ -n ${NMA_DEIT_CKPT:-} && -n ${NMA_DEIT_VAL_DIR:-} ]]; then
                    run_cmd mkdir -p "$deit_dir"
                    run_cmd "$py" "$repo/sw/compiler/deit_compile.py" \
                        --checkpoint "$NMA_DEIT_CKPT" --val-dir "$NMA_DEIT_VAL_DIR" \
                        --layers "${NMA_DEIT_LAYERS:-1}" --out "$deit_dir"
                elif [[ $dry_run == 1 ]]; then
                    echo "[DRY_RUN] (would use NMA_DEIT_DIR=$deit_dir or compile with NMA_DEIT_CKPT + NMA_DEIT_VAL_DIR)"
                else
                    echo "SKIP deit: set NMA_DEIT_DIR (with program.memh/ddr.memh) or NMA_DEIT_CKPT+NMA_DEIT_VAL_DIR" >&2
                    continue
                fi
            fi
            run_cmd env ACLK_PERIOD_NS="$period" NMA_COMPILED_DIR="$deit_dir" \
                NMA_COMPILED_AXI_WORDS="${NMA_DEIT_AXI_WORDS:-4194304}" \
                "$repo/asic/power/saif_sim.sh" compiled "$saif_run"
            ;;
        *)
            echo "unknown workload: $wl (expected qdma, decode, or deit)" >&2
            exit 2
            ;;
    esac
    saif_files["$wl"]="$saif_path"
done

run_dirs=()
for dc_run in "$@"; do
    run_dirs+=("$out_root/$dc_run")
    for wl in $workloads; do
        saif_path="${saif_files[$wl]:-}"
        [[ -n $saif_path ]] || continue
        run_cmd env NMA_SAIF="$saif_path" NMA_WORKLOAD="$wl" NMA_PERIOD_NS="$period" \
            NMA_POWER_CORNERS="$corners" "$repo/asic/run.sh" power "$dc_run"
    done
done

if [[ ${#run_dirs[@]} -gt 0 ]]; then
    run_cmd "$py" "$repo/asic/power/summarize.py" "${run_dirs[@]}"
fi
