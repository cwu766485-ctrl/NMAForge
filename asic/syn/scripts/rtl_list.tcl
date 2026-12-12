# ASIC RTL source list, shared by DC (dc.tcl), Formality (asic/lec/fm.tcl) and
# the ASIC-configuration simulation (asic/power/saif_sim.sh).
#
# The product list is dv/spyglass/a8_rtl.f with the two memories replaced by
# their ASIC forms. The SRAM wrapper ($NMA_SRAM_WRAPPER) is private and is
# appended by the caller.
#
#   source asic/syn/scripts/rtl_list.tcl; set rtl [nma_rtl_list $repo]
#   tclsh asic/syn/scripts/rtl_list.tcl <repo>      prints one absolute path per line
proc nma_rtl_list {repo} {
    set rtl {}
    set fh [open $repo/dv/spyglass/a8_rtl.f]
    while {[gets $fh line] >= 0} {
        set line [string trim $line]
        if {$line eq "" || [string match "#*" $line]} continue
        set f [string map {../../ ""} $line]
        if {$f eq "rtl/memory/ai_scratchpad.v"} { set f asic/syn/rtl/ai_scratchpad_asic.v }
        if {$f eq "rtl/memory/ai_sram_1rw.v"}   { set f asic/syn/rtl/ai_sram_1rw_asic.v }
        lappend rtl $repo/$f
    }
    close $fh
    return $rtl
}

if {[info exists argv0] && [file tail $argv0] eq "rtl_list.tcl"} {
    foreach f [nma_rtl_list [file normalize [lindex $argv 0]]] { puts $f }
}
