# PrimePower averaged-mode power of one corner on the mapped netlist, with a
# simulation SAIF. Started by `asic/run.sh power <run>`, which sets every NMA_*
# variable:
#   NMA_SAIF            SAIF from simulation (asic/power/saif_sim.sh)
#   NMA_SAIF_STRIP      instance path of the DUT in the SAIF (tb_ai_accel_smoke/dut)
#   NMA_WORKLOAD        label for the result line
#   NMA_WINDOW_CYCLES   cycles in the SAIF window (from <saif>.window), or empty
#   NMA_POWER_CORNER    library corner, normally TT25
#
# RTL names are mapped onto the netlist with $NMA_OUT/netlist/$top.saif.map,
# written by dc.tcl (saif_map). A netlist compiled without it (r13 and older)
# relies on read_saif name matching alone; its annotation rate is not a result.
# Nets the SAIF does not annotate keep the default toggle rate: check the
# annotation lines before using any number.
set out      $::env(NMA_OUT)
set top      $::env(NMA_TOP)
set run      [file tail $out]
set corner   $::env(NMA_POWER_CORNER)
set saif     $::env(NMA_SAIF)
set workload $::env(NMA_WORKLOAD)
set rpt      $out/power/${workload}_$corner
file mkdir $rpt

set power_enable_analysis true
set power_analysis_mode averaged
set_app_var link_path [concat * $::env(NMA_STD_DB_$corner) $::env(NMA_SRAM_DB_$corner)]
set_app_var report_default_significant_digits 3
read_verilog $out/netlist/$top.v
current_design $top
if {![link_design $top]} { puts "NMA_FAIL link"; exit 2 }
source $::env(NMA_SDC)

set map $out/netlist/$top.saif.map
set mapped [file exists $map]
if {$mapped} { source $map }
redirect -file $rpt/read_saif.log {
    read_saif -strip_path $::env(NMA_SAIF_STRIP) -report_inconsistent_annotation $rpt/inconsistent.rpt $saif
}

redirect -file $rpt/check_power.rpt { check_power -verbose }
update_power
redirect -file $rpt/switching_activity.rpt { report_switching_activity }
redirect -file $rpt/not_annotated.rpt      { report_switching_activity -list_not_annotated }
redirect -file $rpt/not_annotated_seq.rpt  {
    if {[catch {report_switching_activity -list_not_annotated -type registers} err]} {
        puts "# fallback (-type registers unsupported: $err)"
        report_switching_activity -list_not_annotated -hierarchy
    }
}
set is_macro [join [lmap m $::env(NMA_SRAM_MACRO) {set _ "ref_name==$m"}] " || "]
redirect -file $rpt/sram_activity.rpt {
    set sram_cells [get_cells -hier -quiet -filter $is_macro]
    puts "# SRAM macro instances: [sizeof_collection $sram_cells]"
    set shown 0
    foreach_in_collection sc $sram_cells {
        if {$shown >= 16} { break }
        puts "--- [get_object_name $sc] ([get_attribute $sc ref_name]) ---"
        if {[catch {report_switching_activity [get_pins -of_objects $sc -quiet]} err]} {
            foreach_in_collection sp [get_pins -of_objects $sc -quiet] {
                set tr [get_attribute -quiet $sp toggle_rate]
                set sp_val [get_attribute -quiet $sp static_probability]
                puts "  [get_object_name $sp] dir=[get_attribute -quiet $sp direction] toggle_rate=$tr sp=$sp_val"
            }
        }
        incr shown
    }
}
redirect -file $rpt/power.rpt              { report_power -nosplit -verbose }
redirect -file $rpt/power_hier.rpt         { report_power -nosplit -hierarchy -levels 3 }
redirect -file $rpt/power_groups.rpt       { report_power -nosplit -groups {register combinational sequential memory clock_network io_pad black_box} }
redirect -file $rpt/power_top_cells.rpt    { report_power -nosplit -cell_power -leaf -nworst 50 -sort_by total_power }
redirect -variable sw                      { report_switching_activity }

# Annotation from the overview table: every cell is "count(pct%)" and the first
# column is "From Activity File". Rows about nets add up to the net total; the
# register row is reported on its own.
proc annotation {text} {
    set nets_ann 0; set nets_all 0; set reg ""
    foreach line [split $text \n] {
        set cols [regexp -all -inline {(\d+)\(\s*[\d.]+%\)} $line]
        if {[llength $cols] < 4} continue
        set counts {}
        foreach {all n} $cols { lappend counts $n }
        set total [tcl::mathop::+ {*}$counts]
        if {$total == 0} continue
        set ann [lindex $counts 0]
        if {[regexp -nocase {register|sequential} $line]} {
            set reg [format %.2f [expr {100.0*$ann/$total}]]
        } elseif {[regexp -nocase {net} $line]} {
            incr nets_ann $ann; incr nets_all $total
        }
    }
    set net [expr {$nets_all ? [format %.2f [expr {100.0*$nets_ann/$nets_all}]] : ""}]
    return [list $net $reg]
}
lassign [annotation $sw] net_pct reg_pct

proc mw {w} { return [format %.3f [expr {$w*1e3}]] }
set d [current_design]
set total   [get_attribute $d total_power]
set dynamic [get_attribute $d dynamic_power]
set leakage [get_attribute $d leakage_power]
set memory 0.0
foreach_in_collection c [get_cells -hier -quiet -filter $is_macro] {
    set memory [expr {$memory + [get_attribute $c total_power]}]
}
set line [format "NMA_POWER run=%s corner=%s workload=%s window_cycles=%s total_mw=%s dynamic_mw=%s leakage_mw=%s memory_mw=%s annotated_pct=%s registers_annotated_pct=%s saif_map=%s" \
    $run $corner $workload $::env(NMA_WINDOW_CYCLES) [mw $total] [mw $dynamic] [mw $leakage] [mw $memory] \
    $net_pct $reg_pct $mapped]
set fh [open $rpt/summary.txt w]; puts $fh $line; close $fh
puts $line
exit
