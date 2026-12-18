# `workloads/` — NMAForge Workloads & Benchmark Index

To preserve backward compatibility with all existing simulation, synthesis, and PrimePower scripts, checked-in workload definitions and generators remain at their canonical locations under `sw/workloads/`, `sw/compiler/`, and `benchmark/`. This index documents every workload used in V1.10 verification and ASIC power analysis.

## Canonical Workload Locations

| Workload / Generator | Path | Purpose | Used By |
|---|---|---|---|
| **INT4 Decode Stream** | [sw/compiler/decode_stream_bench.py](../sw/compiler/decode_stream_bench.py) | 290 descriptors, 146 queued DMA loads (3,800,320 B), `1,144,336` cycles @ 400 MHz | PrimePower `decode` (`49.540 mW` CG vs `156.087 mW` Base @ `TT25`) |
| **QDMA + Matrix + SFU Self-Test** | [sw/compiler/qdma_selftest.py](../sw/compiler/qdma_selftest.py) | 45 descriptors, 27 queued DMA transfers (112,128 B), `79,749` cycles @ 400 MHz | `asic/syn/tb/run_spad_checks.sh` & PrimePower `qdma` (`19.025 mW` CG vs `136.136 mW` Base @ `TT25`) |
| **Transformer Micro-Workload** | [sw/workloads/transformer_micro/](../sw/workloads/transformer_micro/README.md) | 86-descriptor QKV / QKᵀ / causal Softmax / AV / FFN micro-workload (`trained_cyclic_h4.json`, `manifest.json`) | `dv/subsystem/top_smoke/sim` (`ai_smoke`, `ai_transformer`) |
| **GPT-2 / DeiT Compilers** | [sw/compiler/gpt2_compile.py](../sw/compiler/gpt2_compile.py), [sw/compiler/deit_compile.py](../sw/compiler/deit_compile.py) | Descriptor program generators for GPT-2 & DeiT studies | [benchmark/](../benchmark/README.md) |
| **Benchmark Artifacts** | [benchmark/](../benchmark/README.md) | Historical CSV/JSON performance sweeps and round17 logs | Architecture & performance reports |
