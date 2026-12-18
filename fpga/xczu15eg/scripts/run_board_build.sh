#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VIVADO_BIN="${VIVADO:-vivado}"
if [ -z "${NMAFORGE_VENDOR_XPR:-}" ] && [ -z "${CIMFORGE_VENDOR_XPR:-}" ]; then
    echo "ERROR: Set NMAFORGE_VENDOR_XPR to your local XCZU15EG reference .xpr" >&2
    exit 1
fi
export SPAD_WORDS_PER_BANK="${SPAD_WORDS_PER_BANK:-32768}"
export NMAFORGE_PL_FREQ_MHZ="${NMAFORGE_PL_FREQ_MHZ:-200}"
exec "$VIVADO_BIN" -mode batch -source "$SCRIPT_DIR/build_board.tcl"
