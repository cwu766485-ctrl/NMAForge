#!/usr/bin/env python3
"""Simulation copy of asic/syn/rtl/ai_scratchpad_asic.v with bank0..bank3 arrays.

The top-level testbench reads the scratchpad storage through
dut...bank0..bank3 (and bank0_parity). The ASIC scratchpad keeps its storage in
SRAM cells, so this copy mirrors every write into arrays of those names. The
mirror is for the testbench only: the SRAM cells remain the storage the design
reads.

    mirror_scratchpad.py <ai_scratchpad_asic.v> <out.v>
"""
import sys


def main(src: str, dst: str) -> None:
    s = open(src).read()
    m = "\n".join(
        f"    reg [31:0] bank{b} [0:WORDS_PER_BANK-1];\n"
        f"    always @(posedge clk) if (g_bank[{b}].enable && g_bank[{b}].write)\n"
        f"        bank{b}[g_bank[{b}].row] <= (bank{b}[g_bank[{b}].row] & ~g_bank[{b}].wmask)"
        f" | (g_bank[{b}].wdata & g_bank[{b}].wmask);"
        for b in range(4))
    m += "\n    reg bank0_parity [0:WORDS_PER_BANK-1];\n"
    i = s.rindex("endmodule")
    open(dst, "w").write(s[:i] + m + s[i:])


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2])
