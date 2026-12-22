"""Audit the matched full-top DC and two-corner PrimeTime results."""
import csv
import os
import re
from pathlib import Path

out = Path(os.environ["OUT"])
rows = []
for mode in (0, 1):
    run = out / f"top_ppa_{mode}"
    dc = run / "dc.log"
    if not dc.exists() or "NMA_COMPILE_DONE unmapped=0" not in dc.read_text(errors="replace"):
        continue
    area = (run / "reports/area_hier.rpt").read_text()
    qor = (run / "reports/qor.rpt").read_text()
    def metric(pattern, contents):
        return re.search(pattern, contents).group(1)
    for corner, prefix in (("SS125", "pt"), ("FFM40", "pt_fast")):
        log = run / f"{prefix}.log"
        if not log.exists() or "R5_TOP_STA_PASS\n" not in log.read_text(errors="replace"):
            continue
        timing = (run / f"{prefix}_qor.rpt").read_text()
        coverage = (run / f"{prefix}_coverage.rpt").read_text()
        checks = (run / f"{prefix}_checks.rpt").read_text()
        row = dict(mode=mode, corner=corner,
                   area_um2=metric(r"Total cell area:\s*([\d.]+)", area),
                   macro_area_um2=metric(r"Macro/Black Box area:\s*([\d.]+)", area),
                   leaf_cells=metric(r"Leaf Cell Count:\s*(\d+)", qor),
                   comb_cells=metric(r"Number of combinational cells:\s*(\d+)", area),
                   seq_cells_excluding_macros=metric(r"Number of sequential cells:\s*(\d+)", area),
                   macros=metric(r"Number of macros/black boxes:\s*(\d+)", area),
                   unmapped=0,
                   unconstrained_endpoint_warning=int(bool(re.search(r"\b(?:warning|error)\b[^\n]*unconstrained", checks, re.I))))
        for kind in ("setup", "hold"):
            if f"No {kind} violations found" in timing:
                wns, tns, num = "0.00", "0.00", "0"
            else:
                m = re.search(kind + r" violations.*?WNS\s+([-\d.]+).*?TNS\s+([-\d.]+).*?NUM\s+(\d+)", timing, re.I | re.S)
                wns, tns, num = m.groups()
            row.update({f"{kind}_wns": wns, f"{kind}_tns": tns, f"{kind}_num": num})
            paths = (run / f"{prefix}_{'worst' if kind == 'setup' else 'hold_paths'}.rpt").read_text()
            row.update({f"{kind}_start": metric(r"Startpoint:\s*([^\n]+)", paths),
                        f"{kind}_end": metric(r"Endpoint:\s*([^\n]+)", paths),
                        f"{kind}_slack": metric(r"slack \((?:MET|VIOLATED)\)\s*([-\d.]+)", paths)})
        for kind in ("setup", "hold", "recovery", "removal", "min_pulse_width"):
            m = re.search(r"^" + kind + r"\s+(\d+)\s+\d+\s+\(\s*\d+%\)\s+(\d+)\s+\(\s*\d+%\)\s+(\d+)", coverage, re.M)
            total, violated, untested = m.groups()
            row.update({f"{kind}_checks": total, f"{kind}_violated": violated, f"{kind}_untested": untested})
        rows.append(row)
assert rows
with (out / "top_ppa_audit.csv").open("w", newline="") as f:
    writer = csv.DictWriter(f, fieldnames=list(rows[0]))
    writer.writeheader()
    writer.writerows(rows)
print(f"Audited {len(rows)} mode/corner pairs")
