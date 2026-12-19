#!/usr/bin/env python3
"""Review direct-source Runtime replays, shape tests and budget admission."""
import argparse
from pathlib import Path
import re

from audit_round2 import check, readc, readj, tags
from audit_combo import write_csv
from run_integrated import GROUPS

COMPARE_FIELDS = (
    "total_cycles", "spad_highwater", "descriptors", "completions",
    "uvm_matrix_launches", "sw_useful_macs", "sw_issued_macs",
    "dma_read_bytes", "dma_write_bytes", "matrix_busy", "matrix_mac_cycles",
    "matrix_overlap", "mmio_total", "cpu_wait_cycles", "spad_contention",
)
BUDGET_REJECT = {0, 1, 12, 13, 14, 16, 18, 20}


def checked_log(path):
    content = path.read_text()
    check("[SW_VAL_PASS]" in content, "missing SW_VAL_PASS")
    for severity in ("WARNING", "ERROR", "FATAL"):
        values = re.findall(r"UVM_" + severity + r"\s*:\s*(\d+)", content)
        check(values and not any(map(int, values)), severity)
    return content


def success_counters(log):
    def get(tag, field):
        rows = [row for row in tags(log, tag) if field in row]
        check(len(rows) == 1, tag)
        return rows[0]
    life = get("CLUSTER_TASK_LIFECYCLE", "descriptors")
    checker = get("SW_VAL_CHECKER_SUMMARY", "launches")
    mac = get("SW_VAL_MATRIX_TELEMETRY", "matrix_launches")
    check(len({int(life["descriptors"]), int(life["retired"]), int(checker["launches"]),
               int(checker["completions"])}) == 1, "retirement accounting")
    for field in ("golden_skips", "unmatched_completions", "duplicate_descriptors", "reset_abandoned"):
        check(int(life[field]) == 0, field)
    check(int(checker["err_cpls"]) == 0, "error completion")
    check(mac["matrix_launches"] == mac["matrix_retired"] and
          mac["launch_shape_macs"] == mac["retired_shape_macs"], "Matrix accounting")
    dma = get("DMA_PREDICTOR_SUMMARY", "spad_addr_checks")
    for field in ("spad_addr_checks", "load_data_checks", "store_data_checks"):
        match = re.fullmatch(r"(\d+)\(err=(\d+)\)", dma[field])
        check(match and int(match[1]) > 0 and int(match[2]) == 0, field)
    return mac


def model_check(log, mode, model):
    baseline = tags(log, "PHASE10_BASELINE")
    layers = tags(log, "PHASE10_LAYER_PASS")
    check(len(baseline) == 1 and sorted(int(row["layer"]) for row in layers) == [1, 2, 3, 4], "layer count")
    check(all(int(row["elements"]) == 1024 for row in layers), "layer element count")
    row = baseline[0]
    check(row["mode"] == str(mode) and row["model"] == model, "model identity")
    check(int(row["outputs"]) == (4096 if model == "TinyGPT2" else 16), "logits")
    check(int(row["sw_useful_macs"]) == (3538944 if model == "TinyGPT2" else 3343360), "useful MACs")
    check(int(row["sw_issued_macs"]) == (3538944 if model == "TinyGPT2" else 3346432), "issued MACs")
    check(row["sw_cpu_macs"] == "0", "CPU fallback")
    mac = success_counters(log)
    check(mac["retired_shape_macs"] == row["sw_issued_macs"], "retired MACs")
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("full", type=Path)
    parser.add_argument("direct", type=Path)
    parser.add_argument("round1", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--recovery", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    ref = {(r["variant"], int(r["case_id"])): r for r in readc(args.round1)}
    models = []
    for group, policy in GROUPS.items():
        root = args.full / group
        for case in (6, 7, 8, 9):
            record = dict(variant=group, case_id=case, verdict="FAIL")
            try:
                cid = 100 * policy + case
                flag = [r for r in readj(root / "results.json") if r[:2] == ["phase10", cid]]
                check(len(flag) == 1 and flag[0][2], "runner failed")
                log = checked_log(root / f"phase10_case{cid}/stdout.log")
                mode = case // 2
                model = "TinyViT" if case % 2 else "TinyGPT2"
                model_check(log, mode, model)
                if policy:
                    observed = tags(log, "V21_POLICY")
                    check(len(observed) == 1 and int(observed[0]["policy"]) == policy, "selected policy")
                rows = [r for r in readc(root / "tables/V1_11_RUNTIME_ABLATION.csv")
                        if r["mode"] == f"M{mode}" and r["model"] == model]
                check(len(rows) == 1 and rows[0]["status"] == "PASS", "metric row")
                row = rows[0]
                ref_group = "exact" if group == "legacy" else "roll_k64" if group == "auto" else group
                if group != "k256":
                    check(all(row[k] == ref[ref_group, case][k] for k in COMPARE_FIELDS), "prototype equivalence")
                else:
                    check(all(row[k] == ref["k64", case][k] for k in
                              ("sw_useful_macs", "sw_issued_macs", "dma_read_bytes", "dma_write_bytes")), "K256 invariant")
                record.update(row, verdict="PASS", arena_peak_B=int(row["spad_highwater"])-9280)
            except Exception as error:
                record["issue"] = str(error)
            models.append(record)
    budgets = []
    budget_root = args.full / "budget"
    for case in range(22):
        record = dict(case_id=case, expected="RANGE" if case in BUDGET_REJECT else "PASS", verdict="FAIL")
        try:
            flag = [r for r in readj(budget_root / "results.json") if r[:2] == ["phase21_budget", case]]
            check(len(flag) == 1 and flag[0][2], "runner failed")
            log = checked_log(budget_root / f"phase21_budget_case{case}/stdout.log")
            if case in BUDGET_REJECT:
                rejected = tags(log, "V21_BUDGET_REJECT")
                check(len(rejected) == 1, "expected clean rejection")
                success_counters(log)
                record.update(rejected[0])
            else:
                baseline = tags(log, "PHASE10_BASELINE")
                check(len(baseline) == 1, "missing baseline")
                record.update(model_check(log, int(baseline[0]["mode"]), baseline[0]["model"]))
                policy = tags(log, "V21_POLICY")
                check(len(policy) == 1, "policy tag")
                record.update(policy[0])
            record["verdict"] = "PASS"
        except Exception as error:
            record["issue"] = str(error)
        budgets.append(record)
    directed = []
    boundary = []
    for gate, case, ok, *_ in readj(args.direct / "results.json"):
        record = dict(gate=gate, case_id=case, verdict="FAIL")
        try:
            check(ok, "runner failed")
            log = checked_log(args.direct / f"{gate}_case{case}/stdout.log")
            if gate == "phase21_gemm":
                if case < 6:
                    shape_rows = tags(log, "V21_GEMM_PASS")
                    check(sorted(int(r["K"]) for r in shape_rows) == [60, 64, 68, 252, 256, 260], "boundary shapes")
                    check(len(tags(log, "V21_BOUNDARY_PASS")) == 1, "post and recovery checks")
                    boundary.extend(dict(case_id=case, **r) for r in shape_rows)
                else:
                    check(len(tags(log, "V21_RECOVERY_PASS")) == 1, "recovery marker")
                    record.update(tags(log, "V21_RECOVERY_PASS")[0])
            record["verdict"] = "PASS"
        except Exception as error:
            record["issue"] = str(error)
        directed.append(record)
    recovery = []
    for gate, case, ok, *_ in readj(args.recovery / "results.json"):
        record = dict(gate=gate, case_id=case, verdict="FAIL")
        try:
            check(ok, "runner failed")
            log = checked_log(args.recovery / f"{gate}_case{case}/stdout.log")
            rows = tags(log, "V21_RECOVERY_PASS")
            check(len(rows) == 1 and rows[0]["generation"] != rows[0]["old_generation"], "recovery generation")
            record.update(rows[0], verdict="PASS")
        except Exception as error:
            record["issue"] = str(error)
        recovery.append(record)
    write_csv(args.output / "recovery_recheck.csv", recovery)
    write_csv(args.output / "model_cases.csv", models)
    write_csv(args.output / "budget_cases.csv", budgets)
    write_csv(args.output / "directed_cases.csv", directed)
    write_csv(args.output / "boundary_gemm.csv", boundary)
    all_rows = models + budgets + directed + recovery
    passed = sum(row["verdict"] == "PASS" for row in all_rows)
    print(f"{passed}/{len(all_rows)} integrated cases CHECKED; {len(boundary)} long-K shape measurements")
    return int(passed != len(all_rows) or len(directed) != 17 or len(boundary) != 36 or len(recovery) != 3)


if __name__ == "__main__":
    raise SystemExit(main())
