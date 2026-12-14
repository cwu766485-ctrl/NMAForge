#!/usr/bin/env python3
"""Parse mutation summary Markdown into killed/survived qualification score."""

import os
import re


def qualify_mutations(summary_md):
    if not summary_md or not os.path.isfile(summary_md):
        return {"killed": 0, "survived": 0, "total": 0, "rows": []}
    rows = []
    killed = 0
    survived = 0
    with open(summary_md, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = re.match(r"^\|\s*(MUT\d+)\s*\|\s*([^|]+)\|\s*([^|]+)\|\s*([^|]+)\|\s*(KILLED|SURVIVED|COMPILE_ERR)\s*\|", line)
            if m:
                status = m.group(5).strip()
                if status == "KILLED":
                    killed += 1
                else:
                    survived += 1
                rows.append({"id": m.group(1), "mode": m.group(2).strip(), "test": m.group(3).strip(), "status": status})
    return {"killed": killed, "survived": survived, "total": killed + survived, "rows": rows}
