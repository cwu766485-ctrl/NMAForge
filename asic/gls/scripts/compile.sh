#!/usr/bin/env bash
# Compile VCS simulation binary for V1.9 GLS (func | timing | rtl).
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
gls_root="$repo/asic/gls"
mode="func"
run_name="r17_top_2p5ns_lec_friendly_cg"
rtl_commit="7bad77d101bf7df361c6ca6e7816c87b56a0c4c2"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)       mode="${2:?}"; shift 2 ;;
        --run)        run_name="${2:?}"; shift 2 ;;
        --rtl-commit) rtl_commit="${2:?}"; shift 2 ;;
        -h|--help)
            echo "Usage: compile.sh [--mode func|timing|rtl] [--run <run_name>] [--rtl-commit <sha>]"
            exit 0
            ;;
        *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
done

export NMA_REPO="$repo"
export NMA_GLS_ROOT="$gls_root"
work_dir="$gls_root/work/$mode"
mkdir -p "$work_dir"

netlist="$repo/asic/out/$run_name/netlist/ai_accel_top.v"
py_bin="/usr/bin/python3"
[[ -x "$py_bin" ]] || py_bin="python3"

case "$mode" in
    func)
        "$py_bin" "$gls_root/scripts/check_models.py" --netlist "$netlist" --stage
        flist="$gls_root/filelists/functional.f"
        vcs_extra=(+define+GLS_BIND_ICG)
        ;;
    timing)
        "$py_bin" "$gls_root/scripts/check_models.py" --netlist "$netlist" --stage
        flist="$gls_root/filelists/timing.f"
        vcs_extra=(+define+GLS_BIND_ICG)
        ;;
    rtl)
        rtl_src="$gls_root/work/rtl_src"
        rm -rf "$rtl_src"
        mkdir -p "$rtl_src"
        git -C "$repo" archive "$rtl_commit" -- rtl | tar -x -C "$rtl_src"
        actual_rtl_sha=$(cd "$rtl_src" && cat $(sed -n 's#^\.\./\.\./##p' "$repo/dv/spyglass/a8_rtl.f") "$repo/asic/syn/rtl"/ai_*_asic.v | sha256sum | cut -d' ' -f1)
        expected_rtl_sha="dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c"
        if [[ "$actual_rtl_sha" != "$expected_rtl_sha" ]]; then
            echo "RTL_SHA_MISMATCH commit=$rtl_commit actual=$actual_rtl_sha expected=$expected_rtl_sha" >&2
            exit 1
        fi
        export NMA_RTL_ROOT="$rtl_src"
        flist="$gls_root/filelists/rtl_ref.f"
        vcs_extra=()
        ;;
    *)
        echo "Invalid --mode $mode (expected func|timing|rtl)" >&2
        exit 2
        ;;
esac

cd "$work_dir"
vcs -full64 -sverilog -timescale=1ns/1ps "${vcs_extra[@]}" \
    -f "$flist" -top gls_top -Mdir=csrc -o simv > compile.log 2>&1 \
    || { echo "COMPILE_FAIL mode=$mode see $work_dir/compile.log" >&2; tail -n 30 compile.log >&2; exit 1; }

if grep -qE "^Error-\[" compile.log; then
    echo "COMPILE_ERROR mode=$mode see $work_dir/compile.log" >&2
    exit 1
fi

echo "NMA_GLS_COMPILE mode=$mode run=$run_name rtl_commit=$rtl_commit simv=$work_dir/simv status=PASS"
