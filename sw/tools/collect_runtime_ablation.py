#!/usr/bin/env python3
"""Collect observed VCS phase10 runs and the immutable Phase 9 M0 table.

A run is supplied as PROFILE:PATH. Failed cases are retained with status
FAIL and never used as a speedup denominator/numerator.
"""
import argparse
import csv
import json
from pathlib import Path
import re


def fields(text, tag):
    match = re.search(r"\[" + tag + r"\]\s+(\w+=.*)", text)
    return dict(re.findall(r"(\w+)=([^\s]+)", match[1])) if match else {}


def write_rows(path, rows):
    cols = list(dict.fromkeys(k for row in rows for k in row))
    with path.open("w", newline="") as f:
        writer = csv.DictWriter(f, cols, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", action="append", required=True, help="PROFILE:PATH")
    parser.add_argument("--baseline", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    historical = list(csv.DictReader(args.baseline.open()))
    reference = {(r["profile"], r["model"], r["seed"]): r["total_cycles"] for r in historical}
    metrics, layers = [], []
    for item in args.run:
        profile, name = item.split(":", 1)
        root = Path(name)
        results = json.loads((root / "results.json").read_text())
        seeds = {(gate, cid): seed for gate, cid, seed in json.loads((root / "cases.json").read_text())}
        for gate, cid, passed, *_ in results:
            if gate != "phase10":
                continue
            log = root / f"phase10_case{cid}" / "stdout.log"
            text = log.read_text(errors="replace")
            base = fields(text, "PHASE10_BASELINE")
            runtime = fields(text, "PHASE10_RUNTIME")
            obs = fields(text, "PHASE11_OBS")
            mac = fields(text, "SW_VAL_MATRIX_TELEMETRY")
            checker = fields(text, "SW_VAL_CHECKER_SUMMARY")
            life = fields(text, "CLUSTER_TASK_LIFECYCLE")
            dma = fields(text, "DMA_PREDICTOR_SUMMARY")
            row = dict(measurement_domain="RTL Simulation", profile=profile,
                       mode=f"M{(cid % 10) // 2}", model="TinyGPT2" if cid % 2 == 0 else "TinyViT",
                       seed=base.get("seed", str(seeds[(gate, cid)])),
                       guarded=base.get("guarded", str(int(cid < 20))),
                       status="PASS" if passed else "FAIL", threshold=base.get("threshold", "256"), evidence=str(log))
            row.update({k: v for k, v in base.items()
                        if k not in {"mode", "model", "seed", "guarded"}})
            row.update(runtime)
            row.update(obs)
            row.update({"uvm_" + k: v for k, v in mac.items()})
            row.update({"uvm_" + k: v for k, v in checker.items()})
            for k, v in dma.items():
                count = re.fullmatch(r"(\d+)\(err=(\d+)\)", v)
                row["uvm_dma_" + k] = count[1] if count else v
                if count:
                    row["uvm_dma_" + k + "_errors"] = count[2]
            cpu_time = re.search(r"CPU Time:\s*([0-9.]+) seconds", text)
            if cpu_time:
                row["sim_cpu_seconds"] = cpu_time[1]
            for k in ("golden_checks", "tensor_words", "golden_skips", "retired", "unmatched_completions"):
                if k in life:
                    row["uvm_" + k] = life[k]
            if base:
                row["mmio_total"] = int(base["mmio_reads"]) + int(base["mmio_writes"])
                row["padding_macs"] = int(base["sw_issued_macs"]) - int(base["sw_useful_macs"])
                useful, cpu = int(base["sw_useful_macs"]), int(base["sw_cpu_macs"])
                row["hw_mac_ratio_pct"] = f"{100 * useful / (useful + cpu):.6f}" if useful + cpu else ""
                row["original_m0_cycles"] = reference.get((profile, row["model"], row["seed"]), "")
                if runtime:
                    row["cycles_excl_object_guard"] = int(base["total_cycles"]) - int(runtime["validation_ticks"])
                if obs and int(obs["observed_cycles"]):
                    row["queue_mean"] = f'{int(obs["queue_sum"]) / int(obs["observed_cycles"]):.6f}'
            if passed:
                if not all((base, runtime, obs, mac, checker, life)):
                    raise ValueError(f"PASS case missing required telemetry: {log}")
                equal = [("total_cycles", "observed_cycles"), ("descriptors", "completions"),
                         ("completions", "uvm_retired"), ("sw_issued_macs", "uvm_retired_shape_macs"),
                         ("dma_read_bytes", "axi_dma_read_bus"), ("dma_write_bytes", "axi_dma_write_valid")]
                for a, b in equal:
                    if int(row[a]) != int(row[b]):
                        raise ValueError(f"Mismatched {a}/{b}: {log}")
                for k in ("sw_cpu_macs", "uvm_err_cpls", "uvm_golden_skips", "uvm_unmatched_completions"):
                    if int(row[k]) != 0:
                        raise ValueError(f"Nonzero {k}: {log}")
                if int(row["uvm_golden_checks"]) <= 0 or (row["mode"] == "M4" and int(row["matrix_overlap"]) <= 0):
                    raise ValueError(f"Missing checker or overlap activity: {log}")
                if int(row["dma_read_bytes"]) or int(row["dma_write_bytes"]):
                    if not dma or any(int(row[k]) for k in row if k.startswith("uvm_dma_") and k.endswith("_errors")):
                        raise ValueError(f"Missing or failed DMA predictor checks: {log}")
                    if int(row["dma_read_bytes"]) and int(row["uvm_dma_load_data_checks"]) <= 0:
                        raise ValueError(f"Missing DMA read checks: {log}")
                    if int(row["dma_write_bytes"]) and int(row["uvm_dma_store_data_checks"]) <= 0:
                        raise ValueError(f"Missing DMA write checks: {log}")
                if text.count("[PHASE10_LAYER_PASS]") != 4:
                    raise ValueError(f"Missing layer checks: {log}")
            metrics.append(row)
            for match in re.findall(r"\[PHASE10_LAYER_PASS\] ([^\n]+)", text):
                layer = dict(re.findall(r"(\w+)=([^\s]+)", match))
                layer.pop("model", None)
                layers.append({**{k: row[k] for k in ("measurement_domain", "profile", "mode", "model",
                                                      "seed", "guarded", "threshold", "status", "evidence")}, **layer})
    def key(r):
        return r["profile"], r["model"], r["seed"], r["guarded"], r["threshold"]
    m0 = {key(r): int(r["total_cycles"]) for r in metrics
          if r["status"] == "PASS" and r["mode"] == "M0" and "total_cycles" in r}
    for r in metrics:
        if r["status"] == "PASS" and key(r) in m0 and "total_cycles" in r:
            r["relative_speedup"] = f'{m0[key(r)] / int(r["total_cycles"]):.6f}'
    lm0 = {(key(r), r["layer"]): int(r["cycles"]) for r in layers
           if r["status"] == "PASS" and r["mode"] == "M0"}
    for r in layers:
        if r["status"] == "PASS" and (key(r), r["layer"]) in lm0:
            r["relative_speedup"] = f'{lm0[(key(r), r["layer"])] / int(r["cycles"]):.6f}'
    args.out.mkdir(parents=True, exist_ok=True)
    write_rows(args.out / "V1_11_RUNTIME_ABLATION.csv", sorted(metrics, key=lambda r: (*key(r), r["mode"])))
    write_rows(args.out / "V1_11_LAYER_PERFORMANCE.csv", sorted(layers, key=lambda r: (*key(r), r["mode"], r["layer"])))


if __name__ == "__main__":
    main()
