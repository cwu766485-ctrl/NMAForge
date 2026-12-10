#!/usr/bin/env python3
"""Count the uncovered condition rows of one module in a merged URG text
report (modinfo.txt) by reviewed category.

usage: ccl_cond_gaps.py <urg dir> [module]   (default ai_tensor_matrix_core)

Categories are per source line (TESTPLAN_ZH.md, int8). A line with no entry
is counted as "timing": prefetch / stream / cache timing combinations that
were not individually proven unreachable. Only the other categories are
excluded in the adjusted figure.
"""
import re
import sys

COND = {
    "ai_tensor_matrix_core": {
        # if/else masking: an earlier branch already covers the row
        "masked": [1811, 1465, 2752, 2382, 1646, 852],
        # start while not IDLE: the dispatcher starts an idle engine only
        "dispatch": [1458, 1653, 2149, 2157, 1689],
        # fault/error flags only come with the accept or response
        "interface": [562, 564, 566, 2681],
        # !gemv_b_stream_enable_r with a cached panel, or bulk fill without
        # K-fold: bulk fill and streaming are set by the same condition
        "dead": [1674, 2524, 2534, 1889, 2871, 846, 1361, 1392, 813, 924],
        # ENABLE_NEXT_K_PREFETCH=0 paths and ARRAY_SIZE constants
        "param": [747, 555, 2406, 2436, 2454, 2116, 2227, 2307],
        # second fault while already in ST_ERROR / ST_ERROR_DRAIN, or the
        # in-order response context check
        "error_state": [2274, 2278, 1640, 1977],
    },
}
EXCLUDED = {"masked", "dispatch", "interface", "dead", "param", "error_state"}


def main():
    path = sys.argv[1].rstrip("/") + "/modinfo.txt"
    mod = sys.argv[2] if len(sys.argv) > 2 else "ai_tensor_matrix_core"
    cmap = {}
    for cat, lines in COND.get(mod, {}).items():
        for ln in lines:
            cmap[ln] = cat
    in_cond, line, counts, total = False, None, {}, None
    for raw in open(path, errors="replace"):
        if raw.startswith("Cond Coverage for Module : "):
            in_cond = raw.split(":", 1)[1].strip() == mod
            continue
        if not in_cond:
            continue
        if re.match(r"^(Toggle|FSM|Branch|Line|Assert) Coverage for Module", raw):
            break
        t = re.match(r"^Conditions\s+(\d+)\s+(\d+)", raw)
        if t and total is None:
            total = (int(t.group(1)), int(t.group(2)))
        m = re.match(r"^ LINE\s+(\d+)", raw)
        if m:
            line = int(m.group(1))
        elif "Not Covered" in raw and line is not None:
            cat = cmap.get(line, "timing")
            counts[cat] = counts.get(cat, 0) + 1
    excl = sum(v for c, v in counts.items() if c in EXCLUDED)
    print(mod, ", ".join(f"{c}={v}" for c, v in sorted(counts.items())))
    if total:
        tot, cov = total
        print(f"cond {cov}/{tot} = {100.0 * cov / tot:.2f} %; excluding {excl} reviewed rows: "
              f"{cov}/{tot - excl} = {100.0 * cov / (tot - excl):.2f} %")


if __name__ == "__main__":
    main()
