#!/usr/bin/env python3
"""Summarize one or more syn/out/<run> directories as Markdown.

    python3 syn/asic/scripts/summarize.py syn/out/opt_top_5ns [syn/out/base_top_5ns ...]

Reads reports/qor.rpt, reports/area_hier.rpt, reports/power_vectorless.rpt,
reports/constraints.rpt and sta/*/summary.txt. Library and macro names are not
printed, so the output can go into tracked documents.
"""
import re
import sys
from pathlib import Path

HIER_DEPTH = 1  # report_area names are relative to the top: "regs_u", "compute_cluster_u/x"
CLUSTER = "compute_cluster_u"


def num(text, label):
    m = re.search(r"^\s*" + re.escape(label) + r":\s*(-?[\d.]+)", text, re.M)
    return float(m.group(1)) if m else None


def qor(run):
    t = (run / "reports/qor.rpt").read_text(errors="replace")
    keys = ["Combinational Area", "Noncombinational Area", "Buf/Inv Area",
            "Macro/Black Box Area", "Cell Area", "Leaf Cell Count",
            "Macro Count", "Sequential Cell Count", "Combinational Cell Count",
            "Nets With Violations", "Max Trans Violations", "Max Cap Violations"]
    r = {k: num(t, k) for k in keys}
    groups = {}
    for m in re.finditer(r"Timing Path Group '([^']+)'(.*?)(?=Timing Path Group|\Z)", t, re.S):
        g = m.group(2)
        groups[m.group(1)] = {
            "levels": num(g, "Levels of Logic"),
            "length": num(g, "Critical Path Length"),
            "slack": num(g, "Critical Path Slack"),
            "tns": num(g, "Total Negative Slack"),
            "nvp": num(g, "No. of Violating Paths"),
            "hold_wns": num(g, "Worst Hold Violation"),
            "hold_tns": num(g, "Total Hold Violation"),
        }
    r["groups"] = groups
    return r


def area_hier(run):
    rows = []
    started = False
    for line in (run / "reports/area_hier.rpt").read_text(errors="replace").splitlines():
        if line.startswith("-----"):
            started = True
            continue
        if not started or not line.strip() or line.startswith("Total"):
            continue
        f = line.split()
        if len(f) < 7:
            continue
        try:
            total, pct, comb, noncomb, bbox = (float(x) for x in f[1:6])
        except ValueError:
            continue
        rows.append((f[0], total, pct, comb, noncomb, bbox))
    # The first row is the top; then its children, and the cluster's children.
    return [r for r in rows
            if r[0].count("/") < HIER_DEPTH or r[0].startswith(CLUSTER + "/")
            and r[0].count("/") == HIER_DEPTH]


def power(run):
    p = run / "reports/power_vectorless.rpt"
    if not p.exists():
        return None
    m = re.search(r"^Total\s+([\d.e+-]+)\s+(\w+)\s+([\d.e+-]+)\s+(\w+)\s+([\d.e+-]+)\s+(\w+)\s+([\d.e+-]+)\s+(\w+)",
                  p.read_text(errors="replace"), re.M)
    if not m:
        return None
    unit = {"pW": 1e-9, "nW": 1e-6, "uW": 1e-3, "mW": 1.0, "W": 1e3}
    vals = [float(m.group(i)) * unit.get(m.group(i + 1), float("nan")) for i in (1, 3, 5, 7)]
    return dict(zip(["internal_mW", "switching_mW", "leakage_mW", "total_mW"], vals))


def sta(run):
    out = []
    for s in sorted((run / "sta").glob("*/summary.txt")):
        kv = dict(x.split("=", 1) for x in s.read_text().split()[1:] if "=" in x)
        out.append(kv)
    return out


def fmt(x, d=0):
    return "n/a" if x is None else f"{x:,.{d}f}"


def main(paths):
    runs = [Path(p) for p in paths]
    print("| Run | " + " | ".join(r.name for r in runs) + " |")
    print("|---|" + "---:|" * len(runs))
    data = [(qor(r), power(r)) for r in runs]
    rows = [("Total cell area (um^2)", lambda q, p: fmt(q["Cell Area"])),
            ("Macro area", lambda q, p: fmt(q["Macro/Black Box Area"])),
            ("Standard-cell area", lambda q, p: fmt((q["Cell Area"] or 0) - (q["Macro/Black Box Area"] or 0))),
            ("  combinational", lambda q, p: fmt(q["Combinational Area"])),
            ("  sequential (noncombinational)", lambda q, p: fmt(q["Noncombinational Area"])),
            ("  buf/inv", lambda q, p: fmt(q["Buf/Inv Area"])),
            ("Macro count", lambda q, p: fmt(q["Macro Count"])),
            ("Sequential cells", lambda q, p: fmt(q["Sequential Cell Count"])),
            ("Leaf cells", lambda q, p: fmt(q["Leaf Cell Count"])),
            ("Max transition violations", lambda q, p: fmt(q["Max Trans Violations"])),
            ("Max capacitance violations", lambda q, p: fmt(q["Max Cap Violations"])),
            ("Vectorless power, total (mW)", lambda q, p: fmt(p and p["total_mW"], 1)),
            ("  leakage (mW)", lambda q, p: fmt(p and p["leakage_mW"], 2))]
    for label, f in rows:
        print(f"| {label} | " + " | ".join(f(q, p) for q, p in data) + " |")
    for r, (q, _) in zip(runs, data):
        print(f"\n**{r.name}** DC path groups (slow corner):\n")
        print("| Group | Levels | Path (ns) | Setup slack | TNS | Violating | Hold WNS |")
        print("|---|---:|---:|---:|---:|---:|---:|")
        for g, v in q["groups"].items():
            print(f"| {g} | {fmt(v['levels'])} | {fmt(v['length'], 3)} | {fmt(v['slack'], 3)} | "
                  f"{fmt(v['tns'], 2)} | {fmt(v['nvp'])} | {fmt(v['hold_wns'], 3)} |")
        st = sta(r)
        if st:
            print(f"\n**{r.name}** PrimeTime:\n")
            print("| Corner | Derate | Setup WNS | Setup TNS | Setup viol. | Reg2reg WNS | Hold WNS | Hold TNS | Hold viol. |")
            print("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
            for s in st:
                print("| " + " | ".join(s.get(k, "") for k in [
                    "corner", "derate", "setup_wns", "setup_tns", "setup_violating_endpoints",
                    "reg2reg_setup_wns", "hold_wns", "hold_tns", "hold_violating_endpoints"]) + " |")
        print(f"\n**{r.name}** area by hierarchy:\n")
        print("| Instance | Total | % | Local comb. | Local seq. | Local macro |")
        print("|---|---:|---:|---:|---:|---:|")
        for name, total, pct, comb, noncomb, bbox in area_hier(r):
            if pct >= 0.5:
                print(f"| {name} | {fmt(total)} | {pct:.1f} | {fmt(comb)} | {fmt(noncomb)} | {fmt(bbox)} |")


if __name__ == "__main__":
    main(sys.argv[1:])
