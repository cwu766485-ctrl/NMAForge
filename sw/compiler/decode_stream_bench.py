#!/usr/bin/env python3
"""Model-free decode-shaped weight-streaming benchmark (no torch needed).

Builds a program-format-v3 image with the Matrix and DMA work of GPT-2-small
decode layers: four activation rows, D=768, 12 heads of 64, FF=3072 in
64-column chunks. Per layer and head: Q, K and V (A = 4x768 activations,
B = 768x64 weights) and the output projection (A = 4x64, B = 64x768,
accumulated into a 4x768 INT32 ACC with the GEMM epilogue). Per FF chunk:
fc1 (768x64) and fc2 (64x768, accumulated). Every weight block streams from
DDR through queued DMA (0x60) into a rotating pool of SPAD slots, as in
gpt2_compile.py with --overlap; INT4 block-exponent expansion is the default.

Attention scores, softmax, LayerNorm, GELU and the KV-cache traffic are left
out: the program measures how weight streaming and the Matrix share time
under different DDR latencies, burst lengths and outstanding-read limits.
It is not a language model and has no accuracy.

Activations are fixed random INT8. Each layer's ACC is checked bit-exactly
against nmaf.intops at the layer's last GEMM, and the final ACC at the end.

    python sw/compiler/decode_stream_bench.py --out /tmp/dsb_i4 --layers 1
    make -C dv/subsystem/top_smoke/sim ai_compiled_program AI_COMPILED_DIR=/tmp/dsb_i4 \\
        AI_COMPILED_SIM_ARGS="+AXI_MEM_READ_LATENCY=100 +AXI_MEM_STREAM=1"
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from nmaf import intops as I             # noqa: E402
from nmaf.program import FLAG_GEMM_ACC, Program   # noqa: E402
from cimforge_mapper import OP_GEMM      # noqa: E402

T, D, H, HD, FF, CH = 4, 768, 12, 64, 3072, 64


def i4_lines(w: np.ndarray) -> np.ndarray:
    """Packed INT8 operand words -> INT8 lines [n, 16] (16 bytes per line)."""
    w = np.asarray(w, np.int64).reshape(-1)
    b = np.stack([(w >> (8 * k)) & 0xFF for k in range(4)], 1).reshape(-1, 16)
    return np.where(b >= 128, b - 256, b)


def pack_i4_fast(lines: np.ndarray) -> np.ndarray:
    """Vectorized I.pack_i4_stream for lines whose values are already INT4
    (shift 0 everywhere): returns the DDR super-block words."""
    lines = np.asarray(lines, np.int64).reshape(-1, 16)
    if lines.min() < -8 or lines.max() > 7:
        raise ValueError("pack_i4_fast needs INT4 values")
    n_sb = -(-len(lines) // I.I4_LINES_PER_SB)
    pad = np.zeros((n_sb * I.I4_LINES_PER_SB - len(lines), 16), np.int64)
    nib = (np.concatenate([lines, pad]) & 0xF).reshape(n_sb, 15, 2, 16)   # sb, beat, half, i
    out = np.zeros((n_sb, 16, 4), np.int64)                               # shift beat stays 0
    # data beat: 128 bits = half 0 (64 bits) then half 1; word w holds bits 32w..32w+31
    for w in range(4):
        h, i0 = divmod(w, 2)
        v = np.zeros((n_sb, 15), np.int64)
        for j in range(8):
            v |= nib[:, :, h, 8 * i0 + j] << (4 * j)
        out[:, 1:, w] = v
    return out.reshape(-1)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--layers", type=int, default=1)
    ap.add_argument("--int8", action="store_true", help="stream INT8 weights (default INT4)")
    ap.add_argument("--slots", type=int, default=8, help="weight-slot pool size")
    ap.add_argument("--seed", type=int, default=20261208)
    ap.add_argument("--reorder", type=int, default=0,
                    help="static reorder window for the in-order dispatcher (0 = off; --overlap)")
    a = ap.parse_args()
    rng = np.random.default_rng(a.seed)
    i4 = not a.int8

    P = Program(overlap=True, hoist=32, reorder=a.reorder)
    XP = P.alloc("XP", T * D)
    H8 = P.alloc("H8", T * CH)
    PROJ = P.alloc("PROJ", T * CH * 4)
    ACC = P.alloc("ACC", T * D * 4)
    w_bytes = D * HD
    if i4:
        w_bytes = -(-w_bytes // 480) * 480
    slots = [P.alloc(f"W{i}", w_bytes) for i in range(a.slots)]

    lo, hi = (-8, 8) if i4 else (-128, 128)
    xp = rng.integers(-128, 128, (T, D))
    h8 = rng.integers(-128, 128, (T, CH))
    P.ddr_put("xp", I.pack_a(xp))
    P.ddr_put("h8", I.pack_a(h8))
    P.dma("xp", XP)
    P.dma("h8", H8)

    rot = [0]

    def slot():
        s = slots[rot[0] % len(slots)]
        rot[0] += 1
        return s

    def weight(name: str, k: int, n: int):
        w = rng.integers(lo, hi, (k, n))
        packed = I.pack_b(w)
        if i4:
            P.ddr_put(name, pack_i4_fast(i4_lines(packed)), align=256)
        else:
            P.ddr_put(name, packed)
        s = slot()
        P.dma(name, s, expand_i4=i4)
        return w, s

    def gemm(name, a_addr, b_addr, dst, m, n, k, acc=False):
        return P.emit(name, OP_GEMM, a_addr, dst, src1=b_addr, bias=0,
                      flags=FLAG_GEMM_ACC if acc else 0, m=m, n=n, k_or_length=k // 4, aux0=1)

    acc = None
    gemms = 0
    for li in range(a.layers):
        acc = None
        first = True
        for h in range(H):
            for kind in ("q", "k", "v"):
                _, s = weight(f"L{li}.w{kind}{h}", D, HD)
                gemm(f"L{li}.h{h}.{kind}", XP, s, PROJ, T, HD, D)
                gemms += 1
            wo, s = weight(f"L{li}.wo{h}", HD, D)
            idx = gemm(f"L{li}.h{h}.o", H8, s, ACC, T, D, HD, acc=not first)
            part = I.gemm(h8, wo, None, 0)
            acc = part if acc is None else I.clamp_i32(acc + part)
            first = False
            gemms += 1
        for c in range(FF // CH):
            _, s = weight(f"L{li}.w1c{c}", D, CH)
            gemm(f"L{li}.c{c}.fc1", XP, s, PROJ, T, CH, D)
            w2, s = weight(f"L{li}.w2c{c}", CH, D)
            idx = gemm(f"L{li}.c{c}.fc2", H8, s, ACC, T, D, CH, acc=True)
            acc = I.clamp_i32(acc + I.gemm(h8, w2, None, 0))
            gemms += 2
        P.checkpoint(idx, ACC, I.words_i32(acc))
    P.final_rows(ACC, I.words_i32(acc), D, T)
    meta = {"bench": "decode_stream", "layers": a.layers, "weights": "int4" if i4 else "int8",
            "slots": a.slots, "seed": a.seed, "gemms": gemms,
            "weight_bytes_ddr": int(P.stats["dma_bytes"])}
    man = P.write(a.out, meta)
    print("DECODE_STREAM_READY " + " ".join(f"{k}={v}" for k, v in meta.items()) + " " +
          " ".join(f"{k}={man.get(k)}" for k in ("descriptors", "segments", "queued_dma",
                                                 "hoisted_dma", "ddr_words", "reordered")))


if __name__ == "__main__":
    main()
