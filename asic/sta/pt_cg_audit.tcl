# PrimeTime clock-gating coverage and ICG test-enable audit.
# Started by `asic/run.sh sta_audit <run>`.
set out    $::env(NMA_OUT)
set top    $::env(NMA_TOP)
set run    [file tail $out]
set corner $::env(NMA_PT_CORNER)
set rpt    $out/sta_audit/$corner
file mkdir $rpt

set_app_var link_path [concat * $::env(NMA_STD_DB_$corner) $::env(NMA_SRAM_DB_$corner)]
set_app_var report_default_significant_digits 3
set_app_var timing_remove_clock_reconvergence_pessimism true
read_verilog $out/netlist/$top.v
current_design $top
if {![link_design $top]} { puts "NMA_FAIL link"; exit 2 }
source -echo -verbose $::env(NMA_SDC)
update_timing -full

redirect -file $rpt/cg_coverage_summary.rpt {
    report_analysis_coverage -check_type {clock_gating_setup clock_gating_hold}
}
redirect -file $rpt/cg_coverage_untested.rpt {
    report_analysis_coverage -status_details untested -check_type {clock_gating_setup clock_gating_hold}
}

set icgs [get_cells -hier -quiet -filter "is_integrated_clock_gating_cell==true"]
set n_icg [sizeof_collection $icgs]
set fh [open $rpt/icg_cells.rpt w]
puts $fh "# ICG cells in $top ($run, $corner): count=$n_icg"
set shown 0
foreach_in_collection c $icgs {
    set cname [get_object_name $c]
    set pins [get_pins -of_objects $c -quiet]
    set te_info ""
    foreach_in_collection p $pins {
        set pname [get_object_name $p]
        set pdir [get_attribute -quiet $p direction]
        set pconst [get_attribute -quiet $p constant_value]
        if {[regexp -nocase {(se|te|test|scan)} $pname]} {
            append te_info " ${pname}(dir=$pdir,const=$pconst)"
        }
    }
    if {$shown < 200} {
        puts $fh "$cname$te_info"
        incr shown
    }
}
if {$n_icg > $shown} {
    puts $fh "... truncated ([expr {$n_icg - $shown}] more ICG cells)"
}
close $fh

set line "NMA_STA_AUDIT run=$run corner=$corner icg_cells=$n_icg"
set sfh [open $rpt/summary.txt w]; puts $sfh $line; close $sfh
puts $line
exit
