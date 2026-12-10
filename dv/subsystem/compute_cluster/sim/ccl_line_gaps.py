#!/usr/bin/env python3
"""Classify the uncovered lines of a merged URG text report (modinfo.txt).

usage: ccl_line_gaps.py <urg dir>

Every uncovered line of tb_ccl_top.dut must fall into one reviewed category
(see TESTPLAN_ZH.md section 6, int7). Lines that match no entry are printed
as UNCLASSIFIED and the script exits 1, so a new gap cannot hide behind the
adjusted number. "timing" entries are reachable in principle but were not
reached by any test; they are not excluded from the adjusted figure.
"""
import re
import sys

# module -> list of (first line, last line, category)
GAPS = {
    "ai_tensor_sfu_core": [
        (556, 561, "research"), (647, 647, "research"), (864, 889, "research"),
        (1064, 1118, "research"),
        (981, 982, "numeric"), (997, 998, "numeric"), (1015, 1015, "numeric"),
        (688, 688, "numeric"), (695, 695, "numeric"), (735, 735, "numeric"),
        (740, 740, "numeric"), (748, 748, "numeric"),
        (792, 793, "dead"),
        (639, 639, "dispatch"), (648, 648, "dispatch"),
        (1125, 1125, "default"),
    ],
    "ai_tensor_sfu_stream": [(537, 538, "numeric"), (778, 778, "default"),
                             (721, 721, "dead")],
    "ai_unsigned_divider": [(67, 67, "numeric")],
    "ai_integer_sqrt": [(39, 39, "numeric")],
    "ai_bf16_mul_fp32": [(146, 146, "numeric")],
    "ai_banked_cnm_core": [(197, 197, "default"), (170, 170, "dispatch")],
    "ai_bank_local_controller": [(176, 176, "default"), (113, 113, "upstream")],
    "ai_conv3x3_linebuffer_core": [(115, 115, "default"), (96, 96, "dispatch")],
    "ai_kv_cache_engine": [(203, 203, "dispatch")],
    "ai_int8_compute_core": [(503, 503, "default")],
    "ai_mixed_precision_dot_fp32_core": [
        (227, 227, "defensive"), (230, 230, "defensive"),
        (317, 317, "dead"), (359, 360, "default"),
    ],
    "ai_tensor_matrix_array": [(159, 172, "tieoff")],
    "ai_tensor_matrix_core": [
        (1471, 1471, "default"), (2963, 2963, "default"),
        (1566, 1566, "dead"), (1582, 1582, "dead"),
        (1617, 1617, "dead"), (1624, 1624, "dead"),
        (1726, 1728, "dead"), (2528, 2530, "dead"),
        (2664, 2673, "dead"), (2843, 2843, "dead"),
        (2891, 2892, "dead"), (2755, 2755, "dead"),
        (2405, 2406, "param"), (2545, 2548, "param"),
        (2573, 2576, "param"), (2603, 2606, "param"),
        (1733, 1735, "timing"), (1740, 1742, "timing"),
        (2536, 2539, "timing"), (2550, 2555, "timing"),
        (2660, 2662, "timing"),
        (1985, 1986, "defensive"), (2283, 2284, "defensive"),
        (2380, 2381, "dispatch"),
    ],
}
EXCLUDED = {"research", "numeric", "dead", "dispatch", "upstream", "default",
            "defensive", "tieoff", "param"}


def classify(mod, line):
    for lo, hi, cat in GAPS.get(mod, []):
        if lo <= line <= hi:
            return cat
    return None


def main():
    path = sys.argv[1].rstrip("/") + "/modinfo.txt"
    mod, in_line = None, False
    total_hdr = {}
    counts, unclassified = {}, []
    for raw in open(path, errors="replace"):
        m = re.match(r"^Module : (\S+)", raw)
        if m:
            mod = m.group(1)
            continue
        if raw.startswith("Line Coverage for Module"):
            in_line = True
            continue
        if re.match(r"^(Cond|Toggle|FSM|Branch|Assert) Coverage for Module", raw):
            in_line = False
            continue
        if not in_line:
            continue
        t = re.match(r"^TOTAL\s+(\d+)\s+(\d+)", raw)
        if t and mod not in total_hdr:
            total_hdr[mod] = (int(t.group(1)), int(t.group(2)))
            continue
        g = re.match(r"^(\d+)\s+(\d+)/(\d+)\s+==>", raw)
        if g:
            ln, hit, tot = int(g.group(1)), int(g.group(2)), int(g.group(3))
            miss = tot - hit
            cat = classify(mod, ln)
            if cat is None:
                unclassified.append((mod, ln, raw.rstrip()))
                cat = "UNCLASSIFIED"
            counts[(mod, cat)] = counts.get((mod, cat), 0) + miss
    tot = sum(v[0] for k, v in total_hdr.items() if k.startswith("ai_"))
    cov = sum(v[1] for k, v in total_hdr.items() if k.startswith("ai_"))
    excl = sum(v for (m, c), v in counts.items() if c in EXCLUDED)
    by_cat = {}
    for (m, c), v in sorted(counts.items()):
        by_cat[c] = by_cat.get(c, 0) + v
        print(f"{m:36s} {c:13s} {v:4d}")
    print("by category:", ", ".join(f"{c}={v}" for c, v in sorted(by_cat.items())))
    print(f"module-definition line coverage: {cov}/{tot} = {100.0 * cov / tot:.2f} %")
    print(f"excluding reviewed unreachable ({excl} statements): "
          f"{cov}/{tot - excl} = {100.0 * cov / (tot - excl):.2f} %")
    for m, ln, txt in unclassified:
        print("UNCLASSIFIED", m, ln, txt)
    sys.exit(1 if unclassified else 0)


if __name__ == "__main__":
    main()
