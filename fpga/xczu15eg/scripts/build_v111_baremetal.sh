#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FPGA_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
XSCT_BIN="${XSCT:-$(command -v xsct)}"
export SPAD_WORDS_PER_BANK="${SPAD_WORDS_PER_BANK:-32768}"
export NMAFORGE_PL_FREQ_MHZ="${NMAFORGE_PL_FREQ_MHZ:-200}"
rm -rf "$FPGA_DIR/build/baremetal_v111"
"$XSCT_BIN" "$SCRIPT_DIR/generate_v111_app.tcl"
ls -lh "$FPGA_DIR/build/baremetal_v111/cimforge_fsbl.elf" "$FPGA_DIR/build/baremetal_v111/nma_v111_fpga_app.elf"
