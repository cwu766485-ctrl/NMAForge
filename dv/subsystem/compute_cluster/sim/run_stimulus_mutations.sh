#!/usr/bin/env bash
# Phase 4 Mandatory Stimulus Integrity Mutation Qualification (M01-M12).
# Usage:
#   bash run_stimulus_mutations.sh [--dry-run]
set -euo pipefail

sim_dir="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$sim_dir/../../../.." && pwd)"
dry_run=0
if [[ ${1:-} == --dry-run ]]; then dry_run=1; fi

out="${OUT:-$repo/runs/compute_cluster_uvm/build_cnm1_bc1}"
stamp="$(date +%Y%m%d_%H%M%S)"
mut_root="$repo/runs/compute_cluster_uvm/stim_mutations_$stamp"
muts="M01 M02 M03 M04 M05 M06 M07 M08 M09 M10 M11 M12"

expected_checker() {
    case "$1" in
        M01|M02|M03|M04|M05|M06) echo "CommandChecker" ;;
        M07|M08)                 echo "MemoryChecker" ;;
        M09|M10)                 echo "ResponseChecker" ;;
        M11|M12)                 echo "TransactionChecker" ;;
    esac
}

if [[ $dry_run == 1 ]]; then
    echo "| ID | Expected Checker | Status |"
    echo "|---|---|---|"
    for m in $muts; do
        echo "| $m | $(expected_checker "$m") | DRY_RUN_OK |"
    done
    echo "STIM_MUTATION_DRY_RUN_PASS count=12"
    exit 0
fi

mkdir -p "$mut_root"
summary="$mut_root/summary.md"
{
    echo "# NMAForge CCL UVM v1.8.1 Stimulus Mutation Qualification ($stamp)"
    echo ""
    echo "| ID | Expected Checker | Status | Log |"
    echo "|---|---|---|---|"
} > "$summary"

killed=0
total=0
for m in $muts; do
    total=$((total + 1))
    rdir="$mut_root/$m"
    mkdir -p "$rdir"
    (cd "$rdir" && "$out/simv" +UVM_TESTNAME=ccl_stimulus_mutation_test +ntb_random_seed=1 \
        +CCL_STIM_MUT="$m" -l "$rdir/run.log") >/dev/null 2>&1 || true
    if grep -q "CCL_STIM_MUT_KILLED id=$m" "$rdir/run.log"; then
        echo "| $m | $(expected_checker "$m") | KILLED | \`$rdir/run.log\` |" >> "$summary"
        killed=$((killed + 1))
    else
        echo "| $m | $(expected_checker "$m") | SURVIVED | \`$rdir/run.log\` |" >> "$summary"
    fi
done

score=$(python3 -c "print('%.2f' % (100.0 * $killed / $total))")
echo "" >> "$summary"
echo "Mutation Score = $killed / $total = ${score}%" >> "$summary"
cat "$summary"
echo "CCL_STIM_MUT_SCORE killed=$killed total=$total score=${score}%"
[[ $killed -eq $total ]]
