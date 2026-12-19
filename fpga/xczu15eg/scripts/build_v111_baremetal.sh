#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FPGA_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
XSCT_BIN="${XSCT:-$(command -v xsct)}"
if [ -e "$FPGA_DIR/build/baremetal_v111" ]; then echo "Use NMAFORGE_SW_BUILD with a fresh output directory" >&2; exit 1; fi
"$XSCT_BIN" "$SCRIPT_DIR/generate_v111_app.tcl"
OUT="${NMAFORGE_SW_BUILD:-$FPGA_DIR/build/baremetal_v111}"
ls -lh "$OUT/cimforge_fsbl.elf" "$OUT/nma_v111_fpga_app.elf"
