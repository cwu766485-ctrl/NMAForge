#!/usr/bin/env python3
"""Summarize LEC and power results of asic/out/<run> directories as Markdown.

    python3 asic/power/summarize.py asic/out/r14_... [asic/out/sfu_lec ...]

Reads lec/summary.txt (NMA_LEC, written by asic/lec/fm.tcl) and
power/*/summary.txt (NMA_POWER, written by asic/power/pt_power.tcl). Only the
result lines are printed: no library, macro or path names, so the output can go
into tracked documents.
"""
import sys
from pathlib import Path

LEC_COLS = ["run", "result", "passing", "failing", "aborted", "unverified",
            "unmatched_ref", "unmatched_impl"]
POWER_COLS = ["run", "workload", "corner", "window_cycles", "total_mw", "dynamic_mw",
              "leakage_mw", "memory_mw", "annotated_pct", "registers_annotated_pct", "saif_map"]
CLOCK_MHZ = 400.0  # energy column uses the product clock


def fields(path: Path, tag: str) -> dict:
    for line in path.read_text(errors="replace").splitlines():
        if line.startswith(tag + " "):
            return dict(x.split("=", 1) for x in line.split()[1:] if "=" in x)
    return {}


def table(cols, rows):
    print("| " + " | ".join(cols) + " |")
    print("|" + "---|" * len(cols))
    for r in rows:
        print("| " + " | ".join(r.get(c, "") for c in cols) + " |")


def energy_uj(r: dict) -> str:
    try:
        return f"{float(r['total_mw']) * int(r['window_cycles']) / CLOCK_MHZ / 1e3:.3f}"
    except (KeyError, ValueError):
        return ""


def main(paths):
    lec, power = [], []
    for p in map(Path, paths):
        s = p / "lec/summary.txt"
        if s.exists():
            lec.append(fields(s, "NMA_LEC"))
        for s in sorted(p.glob("power/*/summary.txt")):
            r = fields(s, "NMA_POWER")
            r["window_energy_uj"] = energy_uj(r)
            power.append(r)
    if lec:
        print("**Formality (RTL vs. DC netlist, with SVF)**\n")
        table(LEC_COLS, lec)
        print()
    if power:
        print(f"**PrimePower averaged, SAIF-annotated (energy at {CLOCK_MHZ:.0f} MHz)**\n")
        table(POWER_COLS + ["window_energy_uj"], power)
    if not lec and not power:
        sys.exit("no lec/summary.txt or power/*/summary.txt under " + " ".join(paths))


if __name__ == "__main__":
    main(sys.argv[1:])
