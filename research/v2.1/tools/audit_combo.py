#!/usr/bin/env python3
"""Audit the V2.1 focus factorial using the frozen Round 2 checks."""
import argparse
import csv
from pathlib import Path

import audit_round2 as audit

ARMS = ("exact", "k64", "roll", "roll_k64")
audit.HASH["roll_k64"] = "dec25ca46eee79b004a8caf79884fa7f82dfbe0f4b161788914599ad6f569668"


def write_csv(path, rows):
    fields = list(dict.fromkeys(key for row in rows for key in row))
    with path.open("x", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, restval="N/A")
        writer.writeheader()
        writer.writerows(rows)


def audit_cases(history, combo):
    cases, layers = [], []
    for arm in ARMS:
        root = combo if arm == "roll_k64" else history
        try:
            info = audit.arm_info(root, arm)
            issue = ""
        except Exception as error:
            info = None
            issue = str(error)
        for case_id in audit.IDS:
            mode, model = audit.MODES[case_id]
            identity = dict(variant=arm, case_id=case_id, mode=mode, model=model)
            row = dict(**identity, audit="INCOMPLETE", issue=issue)
            if info is not None:
                try:
                    metrics, checked_layers = audit.case_info(root, arm, case_id, *info)
                    row.update(metrics, audit="CHECKED", arena_peak_B=int(metrics["spad_highwater"]) - 9280)
                    row.update(final_logits="PASS", layer_checks=4, source_sha256=audit.HASH[arm])
                    layers.extend(dict(layer, **identity) for layer in checked_layers)
                except Exception as error:
                    row.update(audit="FAIL" if not info[0][case_id] else "REVIEW", issue=str(error))
            cases.append(row)
    return cases, layers


def compare(cases):
    index = {(row["variant"], row["case_id"]): row
             for row in cases if row["audit"] == "CHECKED"}
    pairs = []
    for case_id in audit.IDS:
        mode, model = audit.MODES[case_id]
        row = dict(case_id=case_id, mode=mode, model=model, verdict="UNAVAILABLE")
        if all((arm, case_id) in index for arm in ARMS):
            exact, k64, roll, combo = (index[arm, case_id] for arm in ARMS)
            t_exact, t_k64, t_roll, t_combo = (int(item["total_cycles"]) for item in (exact, k64, roll, combo))
            w_k64, w_combo = (int(item["arena_peak_B"]) for item in (k64, combo))
            cycle_limit = min(t_exact * 95 // 100, t_k64 * 102 // 100)
            workspace_limit = w_k64 * 80 // 100
            invariant_fields = ("sw_useful_macs", "sw_issued_macs", "dma_read_bytes", "dma_write_bytes")
            invariant_match = all(len({item[field] for item in (exact, k64, roll, combo)}) == 1
                                  for field in invariant_fields)
            row.update(
                exact_cycles=t_exact, k64_cycles=t_k64, roll_cycles=t_roll, combo_cycles=t_combo,
                exact_workspace_B=exact["arena_peak_B"], k64_workspace_B=w_k64,
                roll_workspace_B=roll["arena_peak_B"], combo_workspace_B=w_combo,
                cycle_reduction_vs_exact_pct=round(100 * (1 - t_combo / t_exact), 5),
                cycle_overhead_vs_k64_pct=round(100 * (t_combo / t_k64 - 1), 5),
                workspace_reduction_vs_k64_pct=round(100 * (1 - w_combo / w_k64), 5),
                interaction_cycles=t_combo - t_k64 - t_roll + t_exact,
                cycle_limit=cycle_limit, workspace_limit_B=workspace_limit,
                mac_dma_match=invariant_match,
                verdict="PASS" if t_combo <= cycle_limit and w_combo <= workspace_limit and invariant_match else "FAIL",
            )
        pairs.append(row)
    return pairs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("round2", type=Path)
    parser.add_argument("combo", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    cases, layers = audit_cases(args.round2.resolve(), args.combo.resolve())
    pairs = compare(cases)
    write_csv(args.output / "combo_cases.csv", cases)
    write_csv(args.output / "combo_layers.csv", layers)
    write_csv(args.output / "combo_pairs.csv", pairs)
    checked = sum(row["audit"] == "CHECKED" for row in cases)
    passed = sum(row["verdict"] == "PASS" for row in pairs)
    print(f"Checked {checked}/16 cases and {len(layers)}/64 layers. Joint gates {passed}/4.")
    return int(checked != 16 or len(layers) != 64 or passed != 4)


if __name__ == "__main__":
    raise SystemExit(main())
