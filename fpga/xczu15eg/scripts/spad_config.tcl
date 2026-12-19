# Single profile source shared by implementation, BSP and JTAG scripts.
set NMA_PROFILE [expr {[info exists ::env(NMAFORGE_PROFILE)] ? $::env(NMAFORGE_PROFILE) : "zu15eg_bringup"}]
if {$NMA_PROFILE ni {zu15eg_bringup zu15eg_bringup_128k zu15eg_bringup_128k_no_ila fpga_optimized}} {error "Unsupported FPGA profile $NMA_PROFILE"}
set profile_file [file normalize [file join [file dirname [info script]] ../../.. config profiles ${NMA_PROFILE}.json]]
set fd [open $profile_file r]; set profile_json [read $fd]; close $fd
proc nma_profile_number {key} {
    global profile_json
    if {![regexp [format {"%s"\s*:\s*([0-9]+)} $key] $profile_json -> value]} {error "Missing profile property $key"}
    return $value
}
foreach key {SPAD_WORDS_PER_BANK ENABLE_CNM ENABLE_MATRIX_B_CACHE DMA_MAX_BURST_BEATS} {set $key [nma_profile_number $key]}
if {[info exists ::env(SPAD_WORDS_PER_BANK)] && $::env(SPAD_WORDS_PER_BANK) != $SPAD_WORDS_PER_BANK} {error "SPAD override conflicts with $NMA_PROFILE; select a matching profile"}
set SPAD_BYTES [expr {16 * $SPAD_WORDS_PER_BANK}]
set PL_FREQ_MHZ [expr {[info exists ::env(NMAFORGE_PL_FREQ_MHZ)] ? $::env(NMAFORGE_PL_FREQ_MHZ) : [nma_profile_number pl_freq_mhz]}]
if {$PL_FREQ_MHZ ni {75 100 150 200 250}} {error "Invalid PL frequency"}
set ENABLE_ILA [expr {[info exists ::env(NMAFORGE_ENABLE_ILA)] ? $::env(NMAFORGE_ENABLE_ILA) : [nma_profile_number enable_ila]}]
if {$ENABLE_ILA ni {0 1}} {error "Invalid ILA flag"}
set MMIO_BASE [nma_profile_number mmio_base]
set HW_VERSION [nma_profile_number hw_version]
if {![regexp {"part"\s*:\s*"([^"]+)"} $profile_json -> FPGA_PART]} {error "Missing part"}
set NMA_FPGA_GENERICS "SPAD_WORDS_PER_BANK=$SPAD_WORDS_PER_BANK ENABLE_CNM=$ENABLE_CNM ENABLE_MATRIX_B_CACHE=$ENABLE_MATRIX_B_CACHE DMA_MAX_BURST_BEATS=$DMA_MAX_BURST_BEATS"
puts "NMA_FPGA_PROFILE=$NMA_PROFILE $NMA_FPGA_GENERICS PL_FREQ_MHZ=$PL_FREQ_MHZ ENABLE_ILA=$ENABLE_ILA PART=$FPGA_PART"
