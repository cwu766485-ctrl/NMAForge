#!/usr/bin/env python3
"""Independent INT8 VDOT / GEMM Oracle matching ai_int8_datapath.v semantics."""

INT32_MIN = -(1 << 31)
INT32_MAX = (1 << 31) - 1


def _to_int8(v):
    v = v & 0xFF
    return v - 256 if v >= 128 else v


def _arith_rshift(val, shift):
    if shift <= 0:
        return val
    return val >> shift


def quantize_int32(acc, scale_shift=0, activation=0):
    """Arithmetic right shift, ReLU/ReLU6, and signed INT32 saturation."""
    shifted = _arith_rshift(acc, scale_shift)
    if activation == 1:  # ACT_RELU
        activated = 0 if shifted < 0 else shifted
    elif activation == 2:  # ACT_RELU6
        if shifted < 0:
            activated = 0
        elif shifted > 6:
            activated = 6
        else:
            activated = shifted
    else:
        activated = shifted

    if activated > INT32_MAX:
        return INT32_MAX
    if activated < INT32_MIN:
        return INT32_MIN
    return activated


def int8_vdot(a_words, b_words, bias=0, scale_shift=0, activation=0):
    """Exact packed-INT8 dot product over 32-bit words."""
    acc = int(bias)
    for aw, bw in zip(a_words, b_words):
        for lane in range(4):
            a_byte = _to_int8((aw >> (8 * lane)) & 0xFF)
            b_byte = _to_int8((bw >> (8 * lane)) & 0xFF)
            acc += a_byte * b_byte
    return quantize_int32(acc, scale_shift=scale_shift, activation=activation)


def int8_gemm(a_mat, b_mat, bias_vec=None, scale_shift=0, activation=0):
    """Exact INT8 matrix multiplication (M x K_bytes) * (K_bytes x N) -> M x N INT32."""
    m = len(a_mat)
    k = len(a_mat[0]) if m else 0
    n = len(b_mat[0]) if k else 0
    out = []
    for r in range(m):
        row = []
        for c in range(n):
            acc = int(bias_vec[c]) if bias_vec is not None else 0
            for idx in range(k):
                acc += _to_int8(a_mat[r][idx]) * _to_int8(b_mat[idx][c])
            row.append(quantize_int32(acc, scale_shift=scale_shift, activation=activation))
        out.append(row)
    return out
