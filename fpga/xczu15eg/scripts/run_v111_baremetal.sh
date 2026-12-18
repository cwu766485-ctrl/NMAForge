#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FPGA_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$FPGA_DIR/../.." && pwd)"
XSCT_BIN="${XSCT:-$(command -v xsct)}"

export NMAFORGE_APP="${NMAFORGE_APP:-$FPGA_DIR/build/baremetal_v111/nma_v111_fpga_app.elf}"
export NMAFORGE_FSBL="${NMAFORGE_FSBL:-$FPGA_DIR/build/baremetal_v111/cimforge_fsbl.elf}"
export NMAFORGE_JTAG_LOG="${NMAFORGE_JTAG_LOG:-$FPGA_DIR/build/board/v111_jtag.log}"
export NMAFORGE_RUN_TIMEOUT_S="${NMAFORGE_RUN_TIMEOUT_S:-300}"
if [ -z "${NMAFORGE_NM:-}" ]; then
    export NMAFORGE_NM="$(command -v aarch64-none-elf-nm)"
fi

"$XSCT_BIN" "$SCRIPT_DIR/jtag_run_baremetal.tcl"
grep -q "^CIMFORGE_BAREMETAL_PASS$" "$NMAFORGE_JTAG_LOG"
echo "JTAG PASS verified: $NMAFORGE_JTAG_LOG"
if [ -n "${UART_LOG:-}" ] && [ -f "$UART_LOG" ]; then
    python3 "$REPO_ROOT/sw/tools/parse_fpga_bench.py" "$UART_LOG" --out "$FPGA_DIR/build/board/v111_fpga_bench_report.md"
fi
