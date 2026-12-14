#!/usr/bin/env python3
"""Parse UVM simulation logs for v1.8.1 integrity and scoreboard summaries."""

import glob
import os
import re


def analyze_logs(log_dir):
    results = []
    if not log_dir or not os.path.isdir(log_dir):
        return results
    for path in sorted(glob.glob(os.path.join(log_dir, "**", "run.log"), recursive=True)):
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            txt = fh.read()
        passed = "CCL_TEST_PASS" in txt
        stim = re.search(r"CCL_STIM_SUMMARY.*", txt)
        mem = re.search(r"CCL_MEM_INTEGRITY_SUMMARY.*", txt)
        sb = re.search(r"CCL_SB_SUMMARY.*", txt)
        results.append({
            "log": path,
            "passed": passed,
            "stim": stim.group(0) if stim else "",
            "mem": mem.group(0) if mem else "",
            "sb": sb.group(0) if sb else "",
        })
    return results
