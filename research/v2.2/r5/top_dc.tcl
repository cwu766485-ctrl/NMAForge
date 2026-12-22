# Design Compiler flow for the product top or any block of it.
# Started by asic/run.sh, which sets every NMA_* variable.
#   NMA_STAGE=elab     analyze, elaborate, link, check_design, memory/register audit
#   NMA_STAGE=compile  the same, then constrain, map and write the netlist
set repo   $::env(NMA_REPO)
set out    $::env(NMA_OUT)
set top    $::env(NMA_TOP)
set corner $::env(NMA_DC_CORNER)
if {[info exists ::env(NMA_BUILD_TCL)] && [file exists $::env(NMA_BUILD_TCL)]} {
    source $::env(NMA_BUILD_TCL)
}
set std_db  $::env(NMA_STD_DB_$corner)
set sram_db $::env(NMA_SRAM_DB_$corner)
file mkdir $out/reports $out/netlist $out/WORK

# NMA_STD_DB_<corner> may list several libraries (multi-Vt: SVT and LVT).
set_app_var target_library $std_db
set_app_var synthetic_library [list dw_foundation.sldb]
set_app_var link_library [concat * $target_library $sram_db $synthetic_library]
set_app_var search_path [concat $search_path $repo]
set_app_var alib_library_analysis_path $::env(NMA_ALIB)
set_app_var hdlin_check_no_latch true
set_app_var report_default_significant_digits 3
set_host_options -max_cores $::env(NMA_CORES)
define_design_lib WORK -path $out/WORK
set_svf $out/netlist/$top.svf
# Hierarchy-map guidance in the SVF for Formality. set_verification_top must
# come right after elaborate, before rename_design (a design modification).
set_app_var hdlin_enable_hier_map true

# Product source list with the memories replaced by their ASIC forms
# (shared with Formality and the ASIC simulation).
set rtl_repo [expr {[info exists ::env(NMA_RTL_REPO)] ? $::env(NMA_RTL_REPO) : $repo}]
source $repo/asic/syn/scripts/rtl_list.tcl
set rtl [nma_rtl_list $rtl_repo]
lappend rtl $::env(NMA_SRAM_WRAPPER)
redirect -tee -file $out/reports/analyze.rpt {
    set defs {}
    if {$::env(FUSION)==1} {set defs {-define AI_ENABLE_SFU_GELU_RQ}}
    if {![analyze -format sverilog -work WORK {*}$defs $rtl]} { puts "NMA_FAIL analyze"; exit 2 }
}
redirect -tee -file $out/reports/elaborate.rpt {
    if {$::env(NMA_PARAMS) eq ""} { set ok [elaborate $top -work WORK] } \
    else { set ok [elaborate $top -work WORK -parameters $::env(NMA_PARAMS)] }
}
if {!$ok} { puts "NMA_FAIL elaborate"; exit 3 }
if {![set_verification_top]} { puts "NMA_FAIL verification_top"; exit 3 }
if {[get_object_name [current_design]] ne $top} { rename_design [current_design] $top }
current_design $top
redirect -tee -file $out/reports/link.rpt { set ok [link] }
if {!$ok} { puts "NMA_FAIL link"; exit 4 }
uniquify -dont_skip_empty_designs

redirect -file $out/reports/check_design.rpt { check_design -nosplit }
redirect -file $out/reports/check_library.rpt { report_lib [get_libs -of_objects [index_collection [get_lib_cells */$::env(NMA_DRIVING_CELL)] 0]] }
set is_macro [join [lmap m $::env(NMA_SRAM_MACRO) {set _ "ref_name==$m"}] " || "]
set macros [get_cells -hier -quiet -filter $is_macro]
set latches [all_registers -level_sensitive]
set bbox [remove_from_collection [get_cells -hier -quiet -filter "is_black_box==true"] $macros]
set flops [remove_from_collection [all_registers -edge_triggered -cells] $macros]
set fh [open $out/reports/audit.rpt w]
puts $fh "top=$top params=$::env(NMA_PARAMS) corner=$corner"
puts $fh "sram_macros=[sizeof_collection $macros]"
puts $fh "latches=[sizeof_collection $latches]"
puts $fh "unresolved_or_empty=[sizeof_collection $bbox]"
puts $fh "flops=[sizeof_collection $flops]"
array set cnt {}
foreach_in_collection c $flops {
    set n [get_object_name $c]; set p [split $n /]
    set key [join [lrange $p 0 [expr {min(1,[llength $p]-2)}]] /]
    if {$key eq ""} { set key "(top)" }
    incr cnt($key)
}
puts $fh "--- flops by hierarchy (two levels) ---"
foreach k [lsort -command {apply {{a b} {upvar #0 cnt cnt; expr {$cnt($b)-$cnt($a)}}}} [array names cnt]] { puts $fh [format "%8d %s" $cnt($k) $k] }
puts $fh "--- largest register arrays ---"
array set arr {}
foreach_in_collection c $flops {
    set n [get_object_name $c]; regsub {_reg.*$} $n {} n; incr arr($n)
}
foreach k [lrange [lsort -command {apply {{a b} {upvar #0 arr arr; expr {$arr($b)-$arr($a)}}}} [array names arr]] 0 24] { puts $fh [format "%8d %s" $arr($k) $k] }
close $fh
puts "NMA_ELAB_DONE"
if {$::env(NMA_STAGE) eq "elab"} { exit 0 }

source $::env(NMA_SDC)
# Record RTL-to-gate name changes so PrimeTime can map an RTL SAIF onto the netlist.
saif_map -start
set_max_fanout 32 [current_design]
set_fix_multiple_port_nets -all -buffer_constants
# With multi-Vt libraries, recover leakage on paths that do not need LVT.
if {[llength $std_db] > 1} {
    if {[catch {set_max_leakage_power 0} msg]} { puts "NMA_WARN leakage constraint: $msg" }
}
group_path -name REG2REG -from [all_registers -clock_pins] -to [all_registers -data_pins]
group_path -name IN  -from [remove_from_collection [all_inputs] [get_ports $::env(NMA_CLK)]]
group_path -name OUT -to [all_outputs]
redirect -file $out/reports/check_timing_pre.rpt { check_timing }

# NMA_CLOCK_GATING=1: DC inserts integrated clock-gating cells (latch-based ICG
# from the target library) for register banks with a common load enable.
# The library ICGs are all *_precontrol (test-enable pin), so the style names a
# control point; without scan insertion DC ties the TE pin to 0.
set compile_opts $::env(NMA_COMPILE_OPTS)
if {$::env(NMA_CLOCK_GATING)} {
    set_clock_gating_style -sequential_cell latch -positive_edge_logic integrated \
        -control_point before -control_signal scan_enable \
        -minimum_bitwidth $::env(NMA_CG_MIN_BITS) -max_fanout $::env(NMA_CG_MAX_FANOUT)
    lappend compile_opts -gate_clock
}
if {![eval compile_ultra $compile_opts]} { puts "NMA_FAIL compile"; exit 5 }
change_names -rules verilog -hierarchy

redirect -file $out/reports/qor.rpt { report_qor }
redirect -file $out/reports/area_hier.rpt { report_area -hierarchy -nosplit }
redirect -file $out/reports/timing_max.rpt { report_timing -delay max -max_paths 20 -nosplit -input_pins -transition_time -capacitance }
redirect -file $out/reports/timing_min.rpt { report_timing -delay min -max_paths 20 -nosplit }
redirect -file $out/reports/constraints.rpt { report_constraint -all_violators -nosplit }
redirect -file $out/reports/check_design_post.rpt { check_design -nosplit }
redirect -file $out/reports/power_vectorless.rpt { report_power -nosplit }
redirect -file $out/reports/reference.rpt { report_reference -nosplit }
if {$::env(NMA_CLOCK_GATING)} {
    redirect -file $out/reports/clock_gating.rpt { report_clock_gating -nosplit }
    redirect -file $out/reports/clock_gating_ungated.rpt { report_clock_gating -ungated -nosplit }
}
write -format ddc -hierarchy -output $out/netlist/$top.ddc
write -format verilog -hierarchy -output $out/netlist/$top.v
write_sdc -nosplit $out/netlist/$top.sdc
saif_map -type ptpx -write_map $out/netlist/$top.saif.map
set_svf -off
set unmapped [get_cells -hier -quiet -filter "is_unmapped==true"]
puts "NMA_COMPILE_DONE unmapped=[sizeof_collection $unmapped]"
exit 0
