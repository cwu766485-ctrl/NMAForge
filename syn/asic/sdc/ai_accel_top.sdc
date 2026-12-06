# NMAForge constraints, used by both DC and PrimeTime. The product top uses
# aclk/aresetn; internal blocks use NMA_CLK/NMA_RST (normally clk/resetn).
# One functional clock; NMA_PERIOD_NS selects the target. There are no false
# paths, multicycle paths or disabled arcs.
set period $::env(NMA_PERIOD_NS)
set clk_port $::env(NMA_CLK)
set rst_port $::env(NMA_RST)

create_clock -name aclk -period $period [get_ports $clk_port]
# Pre-CTS budget: setup covers jitter and expected skew, hold covers skew only.
set_clock_uncertainty -setup 0.15 [get_clocks aclk]
set_clock_uncertainty -hold  0.05 [get_clocks aclk]
set_clock_transition 0.08 [get_clocks aclk]

# AXI, AXI-Lite and irq: 30 % of the period belongs to the integration side.
set data_in [remove_from_collection [all_inputs] [get_ports [list $clk_port $rst_port]]]
set_input_delay  -max [expr {0.30*$period}] -clock aclk $data_in
set_input_delay  -min 0.10                  -clock aclk $data_in
set_output_delay -max [expr {0.30*$period}] -clock aclk [all_outputs]
set_output_delay -min 0.0                   -clock aclk [all_outputs]

# aresetn asserts asynchronously and is released synchronously to aclk by the
# integrator, so recovery and removal are timed, not excluded. The reset tree is
# built with the clock tree in layout; until then the net is ideal.
set_input_delay -max [expr {0.30*$period}] -clock aclk [get_ports $rst_port]
set_input_delay -min 0.10                  -clock aclk [get_ports $rst_port]
set_ideal_network [get_ports $rst_port]

set_driving_cell -lib_cell $::env(NMA_DRIVING_CELL) $data_in
set_load 0.02 [all_outputs]
