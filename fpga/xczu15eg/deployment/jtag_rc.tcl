# JTAG only. No flash operation. Fresh sequence per stage, matched artifacts.
set root [file normalize $::env(RC_PACKAGE)]
proc symaddr {name {elf ""}} {
    if {$elf eq ""} {set elf $::env(RC_ELF)}
    set symbols [exec $::env(RC_NM) -g $elf]
    if {![regexp -line [format {^([0-9a-fA-F]+)\s+\S+\s+%s$} $name] $symbols -> addr]} {error "Missing ELF symbol $name"}
    return 0x$addr
}
proc expect_pc {addr label} {
    set text [rrd pc]
    if {![regexp -nocase {pc\s*[:=]\s*(?:0x)?([0-9a-f]+)} $text -> value]} {
        error "$label did not report a program counter: $text"
    }
    set expected [string trimleft [string range [string tolower $addr] 2 end] 0]
    set actual [string trimleft [string tolower $value] 0]
    if {$actual ne $expected} {
        error "$label PC mismatch: actual=0x$actual expected=0x$expected"
    }
    puts "RC_PC_PASS $label 0x$actual"
}
proc deploy_stage {} {
    global root
    connect -url $::env(RC_SERVER)
    set chain [jtag targets]
    puts "[targets]\n$chain"
    if {$::env(RC_PART) ne "xczu15eg" ||
        [regexp -all -nocase -line {^\s*\d+\s+xczu15(?:eg)?\s+\(idcode 14750093 irlen 12 fpga\)\s*$} $chain] != 1} {
        error "Expected one XCZU15-family TAP with IDCODE 14750093"
    }
    targets -set -nocase -filter {name =~ "APU*"}
    rst -system
    after 3000
    targets -set -nocase -filter {name =~ "PSU"}
    fpga -file [file join $root hw cimforge_board.bit]
    targets -set -nocase -filter {name =~ "APU*"}
    loadhw -hw [file join $root hw cimforge_board.xsa] -regs
    configparams force-mem-access 1
    targets -set -nocase -filter {name =~ "*A53*#0"}
    rst -processor
    dow [file join $root sw cimforge_fsbl.elf]
    set bp [bpadd -addr &XFsbl_Exit]
    con -block -timeout 60
    expect_pc [symaddr XFsbl_Exit [file join $root sw cimforge_fsbl.elf]] FSBL
    bpremove $bp
    uplevel #0 [list source [file join $root hw psu_init.tcl]]
    psu_ps_pl_isolation_removal
    psu_ps_pl_reset_config
    psu_post_config
    rst -processor
    dow $::env(RC_ELF)
    # Startup initializes BSS/data. Inject runtime and nonce after startup.
    set bp [bpadd -addr &main]
    con -block -timeout 30
    expect_pc [symaddr main] main
    bpremove $bp
    mwr [symaddr nma_rc_nonce] 0x$::env(RC_NONCE)
    mwr [symaddr nma_rc_runtime] $::env(RC_RUNTIME)
    set bp [bpadd -addr &_exit]
    configparams force-mem-access 0
    con -block -timeout $::env(RC_TIMEOUT)
    expect_pc [symaddr _exit] exit
    bpremove $bp
    configparams force-mem-access 1
    if {[mrd -value [symaddr nma_rc_result]] != 0} {error "ELF failed"}
    if {$::env(RC_STAGE) >= 3} {
        targets -set -nocase -filter {name =~ "PSU"}
        if {[mrd -value 0xa0000044] != $::env(RC_VERSION) || [mrd -value 0xa0000164] != $::env(RC_SPAD)} {error "Hardware identity mismatch"}
    }
    configparams force-mem-access 0
    disconnect
    puts "RC_JTAG_PASS nonce=$::env(RC_NONCE)"
}
if {[catch {deploy_stage} err]} {puts stderr "RC_JTAG_FAIL $err"; catch {disconnect}; exit 1}
exit 0
