#!/usr/bin/env python3
"""Cross-check CLI for the NMAForge CCL UVM v1.8.1 Python Oracle."""

import argparse
import json
import sys

from int8_oracle import INT32_MAX, INT32_MIN, int8_gemm, int8_vdot, quantize_int32
from fp_oracle import bf16_to_float, float_to_fp32_bits, fp16_to_float, fp_dot_fp32


def run_builtin_vectors():
    # 1. INT8 VDOT signed + bias + shift + ReLU/ReLU6 + saturation
    assert int8_vdot([0x04030201], [0x02020202]) == 20
    assert int8_vdot([0xFFFEFDFC], [0x01010101]) == -10
    assert quantize_int32(-10, scale_shift=0, activation=1) == 0
    assert quantize_int32(100, scale_shift=1, activation=2) == 6
    assert quantize_int32(1 << 40, scale_shift=0, activation=0) == INT32_MAX
    assert quantize_int32(-(1 << 40), scale_shift=0, activation=0) == INT32_MIN

    # 2. INT8 GEMM 2x4 * 4x2
    a_mat = [[1, 2, 3, 4], [-1, -2, -3, -4]]
    b_mat = [[1, 0], [1, 1], [1, 2], [1, 3]]
    assert int8_gemm(a_mat, b_mat, bias_vec=[5, -5]) == [[15, 15], [-5, -25]]

    # 3. FP16 / BF16 subnormal & rounding-carry boundary vectors
    assert abs(fp16_to_float(0x0001) - (2.0 ** -24)) < 1e-12
    assert abs(fp16_to_float(0x03FF) - (1023.0 * (2.0 ** -24))) < 1e-12
    assert bf16_to_float(0x3F80) == 1.0
    # 1.5*2^-128 - 2^-128 -> FP32 subnormal (0.5 * 2^-128 = 2^-129)
    sub_bits = fp_dot_fp32([0x1F80, 0x1F80], [0x1FC0, 0x9F80], fp16=False)
    assert sub_bits != 0 and (sub_bits & 0x7F800000) == 0
    # Subnormal-to-normal carry-out across 2^-126: (127*2^-133) + (1*2^-133) = 2^-126 (normal exp=1)
    norm_carry = fp_dot_fp32([0x007F, 0x0001], [0x3F80, 0x3F80], fp16=False)
    assert norm_carry == 0x00800000
    # Negative subnormal-to-normal carry-out: -2^-126
    neg_carry = fp_dot_fp32([0x807F, 0x8001], [0x3F80, 0x3F80], fp16=False)
    assert neg_carry == 0x80800000
    # 1 - 2^-24 + 1 -> 2.0 (rounding carry)
    assert fp_dot_fp32([0x3F80, 0x3380, 0x3F80], [0x3F80, 0xBF80, 0x3F80], fp16=False) == float_to_fp32_bits(2.0)
    return 13


def cross_check_trace(trace_path):
    with open(trace_path, "r") as fh:
        records = json.load(fh)
    checked = 0
    for idx, rec in enumerate(records):
        kind = rec.get("kind")
        if kind == "int8_vdot":
            got = int8_vdot(
                rec["a_words"],
                rec["b_words"],
                bias=rec.get("bias", 0),
                scale_shift=rec.get("shift", 0),
                activation=rec.get("activation", 0),
            )
            exp = rec["expected"]
            if got != exp:
                raise AssertionError("trace[%d] int8_vdot mismatch: got=%d exp=%d" % (idx, got, exp))
            checked += 1
        elif kind == "fp_dot":
            got = fp_dot_fp32(rec["a_halves"], rec["b_halves"], fp16=bool(rec.get("fp16", True)))
            exp = rec["expected"]
            if got != exp:
                raise AssertionError("trace[%d] fp_dot mismatch: got=0x%08x exp=0x%08x" % (idx, got, exp))
            checked += 1
    return checked


def main():
    ap = argparse.ArgumentParser(description="NMAForge CCL UVM v1.8.1 Python Oracle")
    ap.add_argument("--trace", help="Optional JSON trace exported from SV golden model")
    args = ap.parse_args()

    builtin = run_builtin_vectors()
    traced = cross_check_trace(args.trace) if args.trace else 0
    print("CCL_PYTHON_ORACLE_PASS builtin=%d traced=%d" % (builtin, traced))
    return 0


if __name__ == "__main__":
    sys.exit(main())
