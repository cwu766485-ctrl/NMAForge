#!/usr/bin/env python3
"""CLI entrypoint for NMAForge CCL UVM v1.8.1 AI Verification Orchestrator."""

import argparse
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

from evidence_report import render_report
from mutation_qualifier import qualify_mutations
from regression_analyzer import analyze_logs
from requirement_parser import parse_requirements
from test_generator import generate_commands


def main():
    ap = argparse.ArgumentParser(description="NMAForge CCL UVM v1.8.1 Orchestrator")
    ap.add_argument("--testplan", required=True, help="Path to TESTPLAN_ZH.md")
    ap.add_argument("--logs", default="", help="Optional regression run directory")
    ap.add_argument("--mutations", default="", help="Optional mutation summary.md")
    ap.add_argument("--out", default="", help="Optional output Markdown path")
    ap.add_argument("--dry-run", action="store_true", help="Plan and cross-check Python oracle without running VCS")
    args = ap.parse_args()

    reqs = parse_requirements(args.testplan)
    cmds = generate_commands(reqs)
    reg_results = analyze_logs(args.logs)
    mut_qual = qualify_mutations(args.mutations)

    oracle_script = os.path.join(os.path.dirname(HERE), "ccl_python_oracle", "cross_check.py")
    oracle_status = "NOT_RUN"
    if os.path.isfile(oracle_script):
        proc = subprocess.run([sys.executable, oracle_script], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        oracle_status = proc.stdout.strip().splitlines()[-1] if proc.stdout.strip() else ("RC=%d" % proc.returncode)

    report = render_report(reqs, cmds, reg_results, mut_qual, oracle_status)
    if args.out:
        with open(args.out, "w", encoding="utf-8") as fh:
            fh.write(report)
    print(report)
    print("CCL_ORCHESTRATOR_OK reqs=%d cmds=%d" % (len(reqs), len(cmds)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
