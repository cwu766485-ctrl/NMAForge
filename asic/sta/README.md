# asic/sta — PrimeTime static timing analysis

`pt.tcl` runs pre-layout STA on a DC netlist, one corner per call. Start it
through `asic/run.sh sta <run>`, which loops over the five corners and writes
`asic/out/<run>/sta/<corner>/`. `summarize.py` turns run directories into a
Markdown table.

The analysis uses an ideal clock and no parasitics: it is pre-layout evidence,
not sign-off. Results and status are in the
[product baseline](../../docs/PRODUCT_BASELINE.md) (section 9) and the
[update log](../../docs/project_update_log.md).
