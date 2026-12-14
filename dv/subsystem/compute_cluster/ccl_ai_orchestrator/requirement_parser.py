#!/usr/bin/env python3
"""Parse TPxx and REQ-CL-xxx requirements from TESTPLAN_ZH.md."""

import re


def parse_requirements(testplan_path):
    """Return list of dicts: {id, kind, summary, priority}."""
    reqs = []
    seen = set()
    with open(testplan_path, "r", encoding="utf-8") as fh:
        for line in fh:
            for m in re.finditer(r"\b(TP\d{2}|REQ-CL-\d{3})\b", line):
                rid = m.group(1)
                if rid in seen:
                    continue
                seen.add(rid)
                kind = "testpoint" if rid.startswith("TP") else "requirement"
                prio = "P0" if rid in ("TP01", "TP02", "TP06", "TP07", "TP08", "TP15", "TP17", "TP18", "REQ-CL-004", "REQ-CL-005") else "P1"
                reqs.append({
                    "id": rid,
                    "kind": kind,
                    "priority": prio,
                    "summary": line.strip()[:120],
                })
    return reqs
