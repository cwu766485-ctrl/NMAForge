#!/usr/bin/env bash
# Functional mock only. No real clock, DMA bus, or speedup measurement.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
models=$(realpath "${1:?Model fixture directory required}")
out=$(realpath -m "${2:?New evidence directory required}")
mkdir "$out"
cat > "$out/nma_fpga_config.h" <<'HEADER'
#define NMA_FPGA_MMIO_BASE 0xa0000000u
#define NMA_FPGA_HW_VERSION 0x1000000au
#define NMA_FPGA_SPAD_BYTES_EXPECTED 131072u
#define NMA_FPGA_CNM 0u
#define NMA_FPGA_PL_FREQ_HZ 100000000ULL
#define NMA_FPGA_IRQ_ID 121u
HEADER
cc -std=c11 -O2 -Wall -Wextra -DNMA_XILINX_HOST_STUB \
  -I "$out" -I "$models" -I "$repo/sw/include" -I "$repo/sw/baremetal/phase12" \
  -I "$repo/sw/hal/mock" -I "$repo/sw/hal/xilinx" \
  "$repo/sw/baremetal/phase12/test_paired_mock.c" "$repo/sw/hal/mock/nma_hal_mock.c" \
  "$repo/sw/hal/xilinx/nma_hal_xilinx.c" "$repo"/sw/{driver,runtime,operators,models,golden,benchmark}/*.c \
  -o "$out/paired_mock"
"$out/paired_mock" > "$out/paired_mock.log"
PYTHONPATH="$repo/fpga/xczu15eg/deployment" python3 - "$models" "$out/paired_mock.log" <<'PY'
import sys,zlib,struct
from pathlib import Path
from paired_uart import WORKLOADS,KERNELS,MODES
models=Path(sys.argv[1]);lines=Path(sys.argv[2]).read_text().splitlines()
expected={model:f'{zlib.crc32((models/f"{prefix}_logits.bin").read_bytes()):08x}' for model,prefix in [('TinyGPT2','gpt'),('TinyViT','vit')]}
for name in KERNELS:
    m,n,k=map(int,name.removeprefix('GEMM_').split('x'))
    vals=[sum(((i*k+l)%15-7)*((l*n+j)%13-6) for l in range(k)) for i in range(m) for j in range(n)]
    expected[name]=f'{zlib.crc32(struct.pack(f"<{len(vals)}i",*vals)):08x}'
assert [x for x in lines if x.startswith('RC_PAIR_VALIDATE')]==[f'RC_PAIR_VALIDATE {w} {m} {expected[w]} PASS' for w in WORKLOADS for m in MODES]
assert sum(x.startswith('RC_SAMPLE ') for x in lines)==540
assert not any('RC_CHECK_FAIL' in x for x in lines)
print('HOST MOCK PASS: 15 validation paths, 540 functional samples; mock ticks excluded from performance.')
PY
