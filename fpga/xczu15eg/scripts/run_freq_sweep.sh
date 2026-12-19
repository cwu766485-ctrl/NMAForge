#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VIVADO_BIN="${VIVADO:-vivado}"
exec "$VIVADO_BIN" -mode batch -source "$SCRIPT_DIR/synth_freq_sweep.tcl"
