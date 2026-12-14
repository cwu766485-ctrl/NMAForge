#!/usr/bin/env python3
"""Render NMAForge CCL UVM v1.8.1 Evidence Report in Markdown."""

from model_router import ROUTING_TABLE


def render_report(reqs, cmds, reg_results, mut_qual, oracle_status):
    lines = [
        "# NMAForge CCL UVM v1.8.1 Evidence Report",
        "",
        "## 1. Requirements Parsed",
        "- Total tracked IDs: %d" % len(reqs),
        "",
        "## 2. Risk-Based Model Routing",
        "| Task | Risk | Tier | Rationale |",
        "|---|---|---|---|",
    ]
    for k, v in ROUTING_TABLE.items():
        lines.append("| %s | %s | %s | %s |" % (k, v["risk"], v["tier"], v["reason"]))

    lines.extend([
        "",
        "## 3. Generated Verification Commands (%d)" % len(cmds),
    ])
    for c in cmds[:10]:
        lines.append("- `%s`" % c)
    if len(cmds) > 10:
        lines.append("- ... (%d more)" % (len(cmds) - 10))

    lines.extend([
        "",
        "## 4. Independent Python Oracle",
        "- Status: `%s`" % oracle_status,
        "",
        "## 5. Regression Summary",
        "- Logs analyzed: %d (passed=%d)" % (len(reg_results), sum(1 for r in reg_results if r["passed"])),
        "",
        "## 6. Mutation Qualification",
        "- Killed: %d / %d (survived=%d)" % (mut_qual["killed"], mut_qual["total"], mut_qual["survived"]),
    ])
    return "\n".join(lines) + "\n"
