# Optional per-run CPU budget. Sourced in the parent and child Vivado sessions.
if {[info exists ::env(NMAFORGE_VIVADO_THREADS)]} {
    set threads $::env(NMAFORGE_VIVADO_THREADS)
    if {![string is integer -strict $threads] || $threads < 1 || $threads > 8} {
        error "NMAFORGE_VIVADO_THREADS must be an integer in 1..8"
    }
    set_param general.maxThreads $threads
    puts "NMAFORGE_VIVADO_THREADS=[get_param general.maxThreads]"
}
