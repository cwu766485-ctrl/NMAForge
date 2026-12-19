# Implementation pre-opt hook, loaded on the synthesized board netlist.
# The configured probe list must resolve exactly; a missing/optimized probe
# fails the debug build instead of silently wiring a duplicate IRQ.
set probe_names {desc_done cpl_done cmdq_tail processor_cmdq_head cplq_head processor_cplq_tail matrix_busy core_busy dma_busy dma_error core_error core_spad_valid dma_spad_valid banked_read_valid arb_core_ready dma_spad_line_valid dma_u/arb_dma_ready dma_u/arb_dma_line_ready matrix_line_valid arb_core_line_ready arb_banked_ready}
if {[info exists ::env(NMAFORGE_ILA_PROBES)]} {set probe_names $::env(NMAFORGE_ILA_PROBES)}
set depth 1024
if {[info exists ::env(NMAFORGE_ILA_DEPTH)]} {set depth $::env(NMAFORGE_ILA_DEPTH)}
if {$depth ni {1024 2048 4096}} {error "Invalid internal ILA depth"}
set scope {.*accel_0/inst/}
if {[info exists ::env(NMAFORGE_ILA_SCOPE)]} {set scope $::env(NMAFORGE_ILA_SCOPE)}
if {[info exists ::env(NMAFORGE_ILA_CLOCK_NET)]} {
    set clock_candidates [get_nets -quiet $::env(NMAFORGE_ILA_CLOCK_NET)]
} else {
    set clock_candidates [get_nets -hierarchical -quiet -filter {NAME =~ */pl_clk0 || NAME =~ */ps8_pl_clk0}]
}
if {[llength $clock_candidates] != 1} {error "Internal ILA clock resolution requires one PL clock net: $clock_candidates"}
create_debug_core nma_internal_ila ila
set_property C_DATA_DEPTH $depth [get_debug_cores nma_internal_ila]
set_property C_ADV_TRIGGER true [get_debug_cores nma_internal_ila]
connect_debug_port nma_internal_ila/clk [lindex $clock_candidates 0]
set index 0
foreach name $probe_names {
    if {![regexp {^[a-zA-Z0-9_]+(/[a-zA-Z0-9_]+)*$} $name]} {error "Bad internal probe name $name"}
    set nets [get_nets -hierarchical -quiet -regexp [format {%s%s(\[[0-9]+\])?$} $scope $name]]
    set nets [lsort -dictionary $nets]
    if {![llength $nets]} {error "Internal ILA probe $name resolves to no nets"}
    set parents [lsort -unique [lmap n $nets {file dirname $n}]]
    if {[llength $parents] != 1} {error "Internal ILA probe $name has ambiguous hierarchy: $parents"}
    set_property MARK_DEBUG true $nets
    if {$index > 0} {create_debug_port nma_internal_ila probe}
    set port [get_debug_ports nma_internal_ila/probe$index]
    set_property port_width [llength $nets] $port
    connect_debug_port $port $nets
    puts "NMA_INTERNAL_ILA probe$index=$name width=[llength $nets] nets=$nets"
    incr index
}
