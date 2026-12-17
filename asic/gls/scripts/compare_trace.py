#!/usr/bin/env python3
"""Compare canonical RTL-vs-GLS transaction trace files."""

import argparse
import sys
from pathlib import Path
from typing import List, Tuple


def parse_trace(path: Path) -> List[str]:
    lines: List[str] = []
    for raw in path.read_text().splitlines():
        s = raw.strip()
        if s.startswith("TRACE "):
            lines.append(s)
    return lines


def compare_pair(rtl_path: Path, gls_path: Path) -> Tuple[int, int, List[str]]:
    rtl_lines = parse_trace(rtl_path)
    gls_lines = parse_trace(gls_path)
    diffs: List[str] = []
    n = max(len(rtl_lines), len(gls_lines))
    for i in range(n):
        r = rtl_lines[i] if i < len(rtl_lines) else "<EOF>"
        g = gls_lines[i] if i < len(gls_lines) else "<EOF>"
        if r != g:
            diffs.append(f"line {i+1}: RTL=[{r}] != GLS=[{g}]")
    return min(len(rtl_lines), len(gls_lines)), len(diffs), diffs


def main() -> int:
    ap = argparse.ArgumentParser(description="Compare RTL vs GLS trace files.")
    ap.add_argument("rtl_trace", type=Path)
    ap.add_argument("gls_trace", type=Path)
    args = ap.parse_args()

    if not args.rtl_trace.exists() or not args.gls_trace.exists():
        print("ERROR: missing trace file(s)", file=sys.stderr)
        return 2

    compared, mismatches, diffs = compare_pair(args.rtl_trace, args.gls_trace)
    if compared == 0:
        print("TRACE_COMPARE status=FAIL reason=empty_trace", file=sys.stderr)
        return 1
    if mismatches > 0:
        print(f"TRACE_COMPARE status=FAIL compared={compared} mismatches={mismatches}")
        for d in diffs[:10]:
            print("  " + d)
        return 1
    print(f"TRACE_COMPARE status=PASS compared={compared} mismatches=0")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
