#!/usr/bin/env python3
"""Independent IEEE-754 FP16 / BF16 -> FP32 accumulation & rounding oracle."""

import math
import struct


def fp16_to_float(bits):
    """Decode 16-bit IEEE-754 binary16 (including subnormals, Inf, NaN)."""
    bits &= 0xFFFF
    sign = -1.0 if (bits & 0x8000) else 1.0
    exp = (bits >> 10) & 0x1F
    frac = bits & 0x03FF
    if exp == 0:
        if frac == 0:
            return math.copysign(0.0, sign)
        return sign * (frac / 1024.0) * (2.0 ** -14)
    if exp == 31:
        if frac == 0:
            return sign * float("inf")
        return float("nan")
    return sign * (1.0 + frac / 1024.0) * (2.0 ** (exp - 15))


def bf16_to_float(bits):
    """Decode 16-bit bfloat16 (upper 16 bits of IEEE-754 binary32)."""
    u32 = (bits & 0xFFFF) << 16
    return struct.unpack("<f", struct.pack("<I", u32))[0]


def float_to_fp32_bits(val):
    """Encode Python float to IEEE-754 binary32 uint32 (round-to-nearest-even)."""
    return struct.unpack("<I", struct.pack("<f", float(val)))[0]


def fp32_round(val):
    """Round Python float64 intermediate to exact IEEE-754 binary32 value."""
    return struct.unpack("<f", struct.pack("<f", float(val)))[0]


def fp_dot_fp32(a_halves, b_halves, fp16=True):
    """Sequential FP32 dot-product accumulation matching hardware rounding."""
    decode = fp16_to_float if fp16 else bf16_to_float
    acc = 0.0
    for ah, bh in zip(a_halves, b_halves):
        prod = fp32_round(decode(ah) * decode(bh))
        acc = fp32_round(acc + prod)
    return float_to_fp32_bits(acc)
