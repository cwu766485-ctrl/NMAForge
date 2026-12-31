# Entirely synthetic Tcl command harness. This is offline rehearsal, no XSDB.
set case [lindex $argv 0]
set ::env(RC_PACKAGE) [file dirname [info script]]
foreach {key value} {RC_STAGE 7 RC_ELF mock_input RC_NONCE 1234abcd RC_RUNTIME 3 RC_NM mock_nm RC_SERVER mock_server RC_TIMEOUT 1 RC_PART xczu15eg RC_SPAD 524288 RC_VERSION 268435466} {set ::env($key) $value}
proc connect {args} {puts "OFFLINE connect"}
proc targets {args} {return "APU PSU A53"}
proc jtag {args} {
    global case
    set tap "2  xczu15 (idcode 14750093 irlen 12 fpga)"
    switch -- $case {
        wrong_device {return "2  xczu15 (idcode 14740093 irlen 12 fpga)"}
        duplicate {return "$tap\n3  xczu15eg (idcode 14750093 irlen 12 fpga)"}
        default {return $tap}
    }
}
proc rst {args} {}
proc fpga {args} {puts "OFFLINE fpga"}
proc loadhw {args} {}
proc configparams {args} {}
proc dow {args} {}
proc bpadd {args} {global bp;set bp [lindex $args 1];return 1}
proc con {args} {global case bp;if {$case eq "timeout" && $bp eq "&main"} {error "simulated JTAG timeout"}}
proc bpremove {args} {}
proc rrd {args} {global bp case;switch -- $bp {&XFsbl_Exit {return "pc: 00000000fffc0c08"} &main {if {$case eq "bad_pc"} {return "pc: 0000abcd"};return "pc: 00002000"} &_exit {return "pc: 00003000"}}}
proc mwr {args} {}
proc mrd {args} {global case;set addr [lindex $args end];if {$addr==0x4000} {return [expr {$case eq "app_fail" ? 1 : 0}]};if {$addr==0xa0000044} {return 268435466};if {$addr==0xa0000164} {return 524288};error "unexpected mrd"}
proc disconnect {} {}
proc psu_ps_pl_isolation_removal {} {}
proc psu_ps_pl_reset_config {} {}
proc psu_post_config {} {}
rename exec real_exec
proc exec {args} {return "00000000fffc0c08 T XFsbl_Exit\n00002000 T main\n00003000 T _exit\n00004000 D nma_rc_result\n00005000 D nma_rc_nonce\n00006000 D nma_rc_runtime"}
rename source real_source
proc source {path} {if {[file tail $path] eq "psu_init.tcl"} {return};uplevel 1 [list real_source $path]}
rename after real_after
proc after {args} {}
puts "OFFLINE_DEPLOYMENT_REHEARSAL case=$case"
source [file join [file dirname [info script]] jtag_rc.tcl]
