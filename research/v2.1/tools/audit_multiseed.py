#!/usr/bin/env python3
"""Audit replayed phase10 cases and apply the same per-case factorial gates."""
import argparse
import re
from pathlib import Path

from audit_round2 import check, readc, readj, tags
from audit_combo import ARMS, write_csv

CASES = (16, 17, 18, 19, 26, 27, 28, 29)


def audit_case(root, arm, case):
    build = root / arm
    seed = 20261219 if case < 20 else 20261220
    guard = int(case < 20)
    mode = f"M{case % 10 // 2}"
    model = "TinyViT" if case % 2 else "TinyGPT2"
    result = [row for row in readj(build / "results.json") if row[:2] == ["phase10", case]]
    check(len(result) == 1 and result[0][2] is True, "runner failure")
    path = build / f"phase10_case{case}/stdout.log"
    log = path.read_text()
    check("[SW_VAL_PASS]" in log, "missing PASS")
    for kind in ("WARNING", "ERROR", "FATAL"):
        values = re.findall(r"UVM_" + kind + r"\s*:\s*(\d+)", log)
        check(values and not any(map(int, values)), kind)
    raw = tags(log, "PHASE10_BASELINE")
    layers = tags(log, "PHASE10_LAYER_PASS")
    check(len(raw) == 1 and sorted(int(row["layer"]) for row in layers) == [1, 2, 3, 4], "layer count")
    check(all(row["elements"] == "1024" and int(row["model"]) == case % 2 for row in layers), "layer elements")
    expected = dict(model=model, seed=str(seed), guarded=str(guard), threshold="256")
    check(all(raw[0][k] == v for k, v in expected.items()) and raw[0]["mode"] == mode[1:], "baseline identity")
    metrics = [row for row in readc(build / "tables/V1_11_RUNTIME_ABLATION.csv")
               if row["mode"] == mode and all(row[k] == v for k, v in expected.items())]
    check(len(metrics) == 1, "metric identity")
    row = metrics[0]
    check(row["status"] == "PASS" and row["profile"] == "asic_product", "metric status")
    for field, value in dict(outputs=16 if case % 2 else 4096, sw_useful_macs=3343360 if case % 2 else 3538944,
                             sw_issued_macs=3346432 if case % 2 else 3538944).items():
        check(int(row[field]) == value, field)
    for field in ("total_cycles", "spad_highwater", "sw_issued_macs", "outputs", "dma_read_bytes", "dma_write_bytes", "matrix_mac_cycles"):
        check(row[field] == raw[0][field], field)
    for fields in ("total_cycles observed_cycles", "descriptors completions uvm_retired",
                   "sw_issued_macs uvm_retired_shape_macs", "dma_read_bytes axi_dma_read_bus",
                   "dma_write_bytes axi_dma_write_valid", "uvm_matrix_launches uvm_matrix_retired"):
        check(len({int(row[k]) for k in fields.split()}) == 1, fields)
    for field in ("sw_cpu_macs", "uvm_unmatched_completions", "uvm_err_cpls", "uvm_golden_skips",
                  "uvm_dma_spad_addr_checks_errors", "uvm_dma_load_data_checks_errors", "uvm_dma_store_data_checks_errors"):
        check(int(row[field]) == 0, field)
    for field in ("uvm_golden_checks", "uvm_dma_load_data_checks", "uvm_dma_store_data_checks", "matrix_mac_cycles"):
        check(int(row[field]) > 0, field)
    check(mode != "M4" or int(row["matrix_overlap"]) > 0, "missing M4 overlap")
    return dict(variant=arm, case_id=case, audit="CHECKED", **row, arena_peak_B=int(row["spad_highwater"]) - 9280)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    rows = []
    for arm in ARMS:
        for case in CASES:
            try:
                rows.append(audit_case(args.run, arm, case))
            except Exception as error:
                rows.append(dict(variant=arm, case_id=case, audit="FAIL", issue=str(error)))
    write_csv(args.output / "cases.csv", rows)
    index = {(r["variant"], r["case_id"]): r for r in rows if r["audit"] == "CHECKED"}
    pairs = []
    for case in CASES:
        pair = dict(case_id=case, verdict="UNAVAILABLE")
        if all((arm, case) in index for arm in ARMS):
            exact, k64, roll, combo = (index[arm, case] for arm in ARMS)
            e, k, r, c = (int(item["total_cycles"]) for item in (exact, k64, roll, combo))
            wk, wc = int(k64["arena_peak_B"]), int(combo["arena_peak_B"])
            same = all(len({item[key] for item in (exact, k64, roll, combo)}) == 1
                       for key in ("sw_useful_macs", "sw_issued_macs", "dma_read_bytes", "dma_write_bytes"))
            pair.update(seed=combo["seed"], guarded=combo["guarded"], mode=combo["mode"], model=combo["model"],
                        exact_cycles=e, k64_cycles=k, roll_cycles=r, combo_cycles=c,
                        k64_workspace_B=wk, combo_workspace_B=wc,
                        cycle_reduction_pct=100*(1-c/e), overhead_pct=100*(c/k-1),
                        workspace_reduction_pct=100*(1-wc/wk), interaction=c-k-r+e,
                        mac_dma_match=same,
                        verdict="PASS" if same and c*100 <= e*95 and c*100 <= k*102 and wc*100 <= wk*80 else "FAIL")
        pairs.append(pair)
    write_csv(args.output / "pairs.csv", pairs)
    checked = len(index)
    passed = sum(r["verdict"] == "PASS" for r in pairs)
    print(f"{checked}/32 cases CHECKED; {passed}/8 joint gates PASS")
    return int(checked != 32 or passed != 8)


if __name__ == "__main__":
    raise SystemExit(main())
