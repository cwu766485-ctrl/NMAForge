#!/usr/bin/env bash
# 15-mutant verification suite (MUT01-MUT15) for compute_cluster UVM.
# Usage:
#   bash run_mutations.sh [--dry-run]
# Environment:
#   MUT_LIST   Space-separated subset (default: MUT01..MUT15)
#   OUT        Compiled simv directory (for runtime mutations)
#   VCS        VCS command (default: "vcs -licwait 1")
set -euo pipefail

sim_dir="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$sim_dir/../../../.." && pwd)"
dry_run=0
if [[ ${1:-} == --dry-run ]]; then dry_run=1; fi

out="${OUT:-$repo/runs/compute_cluster_uvm/build_cnm1_bc1}"
vcs_bin="${VCS:-vcs -licwait 1}"
stamp="$(date +%Y%m%d_%H%M%S)"
mut_root="$repo/runs/compute_cluster_uvm/mutations_$stamp"
default_muts="MUT01 MUT02 MUT03 MUT04 MUT05 MUT06 MUT07 MUT08 MUT09 MUT10 MUT11 MUT12 MUT13 MUT14 MUT15 MUT16 MUT17"
mut_list="${MUT_LIST:-$default_muts}"

# Mutation catalog:
#   MUT01: Driver drives M=N (corrupted field)           -> CCL_STIM_MISMATCH
#   MUT02: Driver drops launch_valid pulse               -> CCL_STIM_DROP
#   MUT03: Driver sends duplicate launch_valid           -> CCL_STIM_DUP
#   MUT04: RTL INT8 signed->unsigned                     -> CCL_MISMATCH
#   MUT05: RTL MAC add->sub                              -> CCL_MISMATCH
#   MUT06: Matrix write address +4 bytes                 -> CCL_LEDGER
#   MUT07: Word req_addr perturbed during stall          -> CCL_PROTOCOL
#   MUT08: Engine completes with inflight > 0            -> CCL_EARLY_DONE
#   MUT09: Late write after abort                        -> CCL_LATE_WRITE
#   MUT10: RTL unlatched length in last_k                -> CCL_MISMATCH|CCL_LEDGER
#   MUT11: Watchdog limit forced to 0                    -> CCL_MISMATCH|CCL_STIM_MISMATCH
#   MUT12: Stale completion emitted after reset          -> CCL_SB
#   MUT13: Scoreboard skips SPAD word comparison         -> CCL_TEST_FAIL
#   MUT14: SVA a_word_req_stable deleted (+MUT07)        -> NO_CCL_PROTOCOL
#   MUT15: Golden model output word corrupted            -> CCL_MISMATCH

check_patch_target() {
    local file="$1" pattern="$2"
    grep -qF "$pattern" "$repo/$file" || {
        echo "DRY_RUN_ERROR: pattern '$pattern' not found in $file" >&2
        exit 2
    }
}

validate_dry_run() {
    check_patch_target "rtl/compute/int8/ai_int8_datapath.v" "wire signed [7:0] a0 = a_word[7:0];"
    check_patch_target "rtl/compute/int8/ai_int8_datapath.v" "assign accumulator_sum = accumulator + product0 + product1 +"
    check_patch_target "rtl/compute/int8/ai_int8_compute_core.v" "assign last_k = use_length_as_k ? (k_r == (length_r - 16'd1)) :"
    check_patch_target "dv/subsystem/compute_cluster/tb/ccl_launch_if.sv" "a_word_req_stable: assert property"
    echo "| ID | Mode | Test | Expected Checker | Status |"
    echo "|---|---|---|---|---|"
    for m in $mut_list; do
        case "$m" in
            MUT01) echo "| $m | runtime | ccl_smoke_test | CCL_STIM_MISMATCH | DRY_RUN_OK |" ;;
            MUT02) echo "| $m | runtime | ccl_smoke_test | CCL_STIM_DROP | DRY_RUN_OK |" ;;
            MUT03) echo "| $m | runtime | ccl_smoke_test | CCL_STIM_DUP | DRY_RUN_OK |" ;;
            MUT04) echo "| $m | rtl | ccl_smoke_test | CCL_MISMATCH | DRY_RUN_OK |" ;;
            MUT05) echo "| $m | rtl | ccl_smoke_test | CCL_MISMATCH | DRY_RUN_OK |" ;;
            MUT06) echo "| $m | runtime | ccl_smoke_test | CCL_LEDGER | DRY_RUN_OK |" ;;
            MUT07) echo "| $m | runtime | ccl_smoke_test | CCL_PROTOCOL | DRY_RUN_OK |" ;;
            MUT08) echo "| $m | runtime | ccl_smoke_test | CCL_EARLY_DONE | DRY_RUN_OK |" ;;
            MUT09) echo "| $m | runtime | ccl_abort_test | CCL_LATE_WRITE | DRY_RUN_OK |" ;;
            MUT10) echo "| $m | rtl | ccl_opcode_test | CCL_MISMATCH/CCL_LEDGER | DRY_RUN_OK |" ;;
            MUT11) echo "| $m | runtime | ccl_watchdog_test | CCL_MISMATCH/CCL_STIM_MISMATCH | DRY_RUN_OK |" ;;
            MUT12) echo "| $m | runtime | ccl_reset_test | CCL_SB | DRY_RUN_OK |" ;;
            MUT13) echo "| $m | runtime | ccl_selfcheck_test | CCL_TEST_FAIL | DRY_RUN_OK |" ;;
            MUT14) echo "| $m | sva | ccl_smoke_test(+MUT07) | !CCL_PROTOCOL | DRY_RUN_OK |" ;;
            MUT15) echo "| $m | runtime | ccl_smoke_test | CCL_MISMATCH | DRY_RUN_OK |" ;;
            MUT16) echo "| $m | runtime | ccl_smoke_test | CCL_MEM_PRELOAD | DRY_RUN_OK |" ;;
            MUT17) echo "| $m | runtime | ccl_smoke_test | CCL_MEM_RSP_ERR | DRY_RUN_OK |" ;;
            *) echo "Unknown mutant: $m" >&2; exit 2 ;;
        esac
    done
    echo "MUTATION_DRY_RUN_PASS count=$(wc -w <<< "$mut_list")"
}

if [[ $dry_run == 1 ]]; then
    validate_dry_run
    exit 0
fi

mkdir -p "$mut_root"
summary="$mut_root/summary.md"
{
    echo "# Compute-Cluster Mutation Suite ($stamp)"
    echo ""
    echo "| ID | Mode | Test | Expected Checker | Status | Log |"
    echo "|---|---|---|---|---|---|"
} > "$summary"

killed=0
survived=0

run_runtime_mut() {
    local id="$1" test_name="$2" expected_re="$3" extra_knobs="${4:-}"
    local rdir="$mut_root/$id"
    mkdir -p "$rdir"
    (cd "$rdir" && "$out/simv" +UVM_TESTNAME="$test_name" +ntb_random_seed=1 \
        +CCL_MUT="$id" $extra_knobs -l "$rdir/run.log") >/dev/null 2>&1 || true
    if ! grep -q "CCL_TEST_PASS" "$rdir/run.log" && grep -qE "$expected_re" "$rdir/run.log"; then
        echo "| $id | runtime | $test_name | \`$expected_re\` | KILLED | \`$rdir/run.log\` |" >> "$summary"
        killed=$((killed + 1))
    else
        echo "| $id | runtime | $test_name | \`$expected_re\` | SURVIVED | \`$rdir/run.log\` |" >> "$summary"
        survived=$((survived + 1))
    fi
}

compile_and_run_mut() {
    local id="$1" orig_rel="$2" py_patch="$3" test_name="$4" expected_re="$5" extra_knobs="${6:-}" invert="${7:-0}"
    local rdir="$mut_root/$id"
    local msrc="$rdir/mut_src/$(basename "$orig_rel")"
    mkdir -p "$rdir/mut_src"
    cp "$repo/$orig_rel" "$msrc"
    python3 -c "$py_patch" "$msrc"
    sed "s|$orig_rel|$msrc|g" "$repo/dv/subsystem/compute_cluster/sim/ccl.f" > "$rdir/ccl_mut.f"
    sed -i "s|filelists/compute_cluster.f|$rdir/compute_cluster_mut.f|g" "$rdir/ccl_mut.f"
    sed "s|$orig_rel|$msrc|g" "$repo/filelists/compute_cluster.f" > "$rdir/compute_cluster_mut.f"
    (cd "$repo" && $vcs_bin -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \
        +define+VCS +define+CCL_ENABLE_CNM=1 +define+CCL_ENABLE_MATRIX_B_CACHE=1 \
        -assert svaext -Mdir="$rdir/csrc" -f "$rdir/ccl_mut.f" -top tb_ccl_top \
        -o "$rdir/simv" -l "$rdir/compile.log") >/dev/null 2>&1 || true
    if [[ ! -x $rdir/simv ]]; then
        echo "| $id | compile | $test_name | \`$expected_re\` | COMPILE_ERR | \`$rdir/compile.log\` |" >> "$summary"
        survived=$((survived + 1))
        return
    fi
    (cd "$rdir" && "$rdir/simv" +UVM_TESTNAME="$test_name" +ntb_random_seed=1 \
        $extra_knobs -l "$rdir/run.log") >/dev/null 2>&1 || true
    if [[ $invert == 1 ]]; then
        # SVA deletion mutant: killed if expected_re does NOT fire (proving SVA was active)
        if ! grep -qE "$expected_re" "$rdir/run.log"; then
            echo "| $id | sva | $test_name | \`!$expected_re\` | KILLED | \`$rdir/run.log\` |" >> "$summary"
            killed=$((killed + 1))
        else
            echo "| $id | sva | $test_name | \`!$expected_re\` | SURVIVED | \`$rdir/run.log\` |" >> "$summary"
            survived=$((survived + 1))
        fi
    else
        if ! grep -q "CCL_TEST_PASS" "$rdir/run.log" && grep -qE "$expected_re" "$rdir/run.log"; then
            echo "| $id | rtl | $test_name | \`$expected_re\` | KILLED | \`$rdir/run.log\` |" >> "$summary"
            killed=$((killed + 1))
        else
            echo "| $id | rtl | $test_name | \`$expected_re\` | SURVIVED | \`$rdir/run.log\` |" >> "$summary"
            survived=$((survived + 1))
        fi
    fi
}

for m in $mut_list; do
    case "$m" in
        MUT01) run_runtime_mut MUT01 ccl_smoke_test "CCL_STIM_MISMATCH" ;;
        MUT02) run_runtime_mut MUT02 ccl_smoke_test "CCL_STIM_DROP" ;;
        MUT03) run_runtime_mut MUT03 ccl_smoke_test "CCL_STIM_DUP" ;;
        MUT04) compile_and_run_mut MUT04 "rtl/compute/int8/ai_int8_datapath.v" \
                   "import sys; p=sys.argv[1]; s=open(p).read().replace('wire signed [7:0] a0 = a_word[7:0];','wire [7:0] a0 = a_word[7:0];',1); open(p,'w').write(s)" \
                   ccl_smoke_test "CCL_MISMATCH" ;;
        MUT05) compile_and_run_mut MUT05 "rtl/compute/int8/ai_int8_datapath.v" \
                   "import sys; p=sys.argv[1]; s=open(p).read().replace('assign accumulator_sum = accumulator + product0 + product1 +','assign accumulator_sum = accumulator - product0 - product1 -',1); open(p,'w').write(s)" \
                   ccl_smoke_test "CCL_MISMATCH" ;;
        MUT06) run_runtime_mut MUT06 ccl_smoke_test "CCL_LEDGER" ;;
        MUT07) run_runtime_mut MUT07 ccl_smoke_test "CCL_PROTOCOL" "+CCL_READY_PCT=50" ;;
        MUT08) run_runtime_mut MUT08 ccl_smoke_test "CCL_EARLY_DONE" ;;
        MUT09) run_runtime_mut MUT09 ccl_abort_test "CCL_LATE_WRITE" ;;
        MUT10) compile_and_run_mut MUT10 "rtl/compute/int8/ai_int8_compute_core.v" \
                   "import sys; p=sys.argv[1]; s=open(p).read().replace(\"assign last_k = use_length_as_k ? (k_r == (length_r - 16'd1)) :\",\"assign last_k = use_length_as_k ? (k_r == (length - 16'd1)) :\",1); open(p,'w').write(s)" \
                   ccl_opcode_test "CCL_MISMATCH|CCL_LEDGER" ;;
        MUT11) run_runtime_mut MUT11 ccl_watchdog_test "CCL_MISMATCH|CCL_STIM_MISMATCH" ;;
        MUT12) run_runtime_mut MUT12 ccl_reset_test "CCL_SB" ;;
        MUT13) run_runtime_mut MUT13 ccl_selfcheck_test "CCL_TEST_FAIL" ;;
        MUT14) compile_and_run_mut MUT14 "dv/subsystem/compute_cluster/tb/ccl_launch_if.sv" \
                   "import sys,re; p=sys.argv[1]; s=open(p).read(); s=re.sub(r'a_word_req_stable:.*?end\\s*','a_word_req_stable: assert property (@(posedge aclk) 1\\'b1);\\n',s,flags=re.S); open(p,'w').write(s)" \
                   ccl_smoke_test "CCL_PROTOCOL" "+CCL_MUT=MUT07 +CCL_READY_PCT=50" 1 ;;
        MUT15) run_runtime_mut MUT15 ccl_smoke_test "CCL_MISMATCH" ;;
        MUT16) run_runtime_mut MUT16 ccl_smoke_test "CCL_MEM_PRELOAD" ;;
        MUT17) run_runtime_mut MUT17 ccl_smoke_test "CCL_MEM_RSP_ERR" ;;
    esac
done

cat "$summary"
echo "CCL_MUTATION_SUMMARY killed=$killed survived=$survived total=$((killed + survived)) summary=$summary"
[[ $survived -eq 0 ]]
