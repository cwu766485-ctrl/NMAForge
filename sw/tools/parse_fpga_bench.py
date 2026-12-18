#!/usr/bin/env python3
"""Parse NMA_BENCH_CSV lines from FPGA UART or VCS simulation logs into Markdown."""

import argparse
import csv
import io
import pathlib
import sys
from typing import Dict, List


def parse_log(log_path: pathlib.Path) -> List[Dict[str, str]]:
    text = log_path.read_text(encoding="utf-8", errors="replace")
    header_line = None
    data_lines = []
    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("NMA_BENCH_CSV_HEADER,"):
            header_line = line[len("NMA_BENCH_CSV_HEADER,"):]
        elif line.startswith("NMA_BENCH_CSV,"):
            data_lines.append(line[len("NMA_BENCH_CSV,"):])

    if not header_line or not data_lines:
        return []

    buf = io.StringIO("\n".join([header_line] + data_lines))
    return list(csv.DictReader(buf))


def build_markdown(rows: List[Dict[str, str]], src_name: str) -> str:
    lines = [
        "# NMAForge V1.11 Benchmark Report",
        "",
        f"- Source log: `{src_name}`",
        f"- Workloads parsed: {len(rows)}",
        "",
        "## 1. Phase 7 Performance & Correctness Summary",
        "",
        "| Workload | MACs | Kernel Cyc | MAC/cyc | GOPS | Util% | DMA MB/s | Overlap% | BankCnfl% | CmdLat (us) | K-Speedup | E2E-Speedup | Tok/s or Img/s | HW Ops% | HW MACs% | MaxErr |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in rows:
        tok_or_img = (
            r["tokens_per_sec"]
            if float(r.get("tokens_per_sec", "0") or 0) > 0.0
            else r.get("images_per_sec", "0.00")
        )
        lines.append(
            f"| {r['name']} | {r['mac_ops']} | {r['npu_kernel_cycles']} | "
            f"{r['mac_per_cycle']} | {r['gops']} | {r['array_util_pct']}% | "
            f"{r['dma_bw_mb_s']} | {r['overlap_pct']}% | {r['bank_conflict_pct']}% | "
            f"{r['cmd_latency_us']} | {r['kernel_speedup']}x | {r['e2e_speedup']}x | "
            f"{tok_or_img} | {r['hw_op_ratio_pct']}% | {r['hw_mac_ratio_pct']}% | {r['max_abs_err']} |"
        )

    lines.extend(["", "## 2. Automated Bottleneck Notes", ""])
    for r in rows:
        notes = []
        util = float(r.get("array_util_pct", "0") or 0)
        cnfl = float(r.get("bank_conflict_pct", "0") or 0)
        lat = float(r.get("cmd_latency_us", "0") or 0)
        if float(r.get("mac_ops", "0") or 0) > 0 and util < 30.0:
            notes.append(f"low systolic array utilization ({util:.1f}%)")
        if cnfl > 5.0:
            notes.append(f"elevated SPAD bank conflict ({cnfl:.2f}%)")
        if lat > 20.0:
            notes.append(f"high command round-trip latency ({lat:.2f} us)")
        if not notes:
            notes.append("nominal")
        lines.append(f"- **{r['name']}**: {', '.join(notes)}.")
    lines.append("")
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description="Parse NMA_BENCH_CSV lines into a Markdown report.")
    ap.add_argument("log", type=pathlib.Path, help="Input UART or simulation log file")
    ap.add_argument("--out", type=pathlib.Path, default=None, help="Output Markdown path (default stdout)")
    args = ap.parse_args()

    rows = parse_log(args.log)
    if not rows:
        print(f"ERROR: No NMA_BENCH_CSV rows found in {args.log}", file=sys.stderr)
        return 1

    md = build_markdown(rows, str(args.log))
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(md, encoding="utf-8")
    else:
        print(md)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
