# Elaboration-time product geometry. Validation must match the loaded bitstream.
set SPAD_WORDS_PER_BANK [expr {[info exists ::env(SPAD_WORDS_PER_BANK)] ? $::env(SPAD_WORDS_PER_BANK) : 8192}]
if {$SPAD_WORDS_PER_BANK ni {8192 32768}} {
    error "XCZU15EG product profile requires 8192 or 32768 SPAD words/bank"
}
set SPAD_BYTES [expr {16 * $SPAD_WORDS_PER_BANK}]
# Explicit FPGA profile parameters, matching config/profiles/fpga_optimized.json.
# A 512 KiB SPAD geometry override remains supported for A/B implementation.
set ENABLE_CNM 1
set ENABLE_MATRIX_B_CACHE 1
set DMA_MAX_BURST_BEATS 16
set NMA_FPGA_GENERICS "SPAD_WORDS_PER_BANK=$SPAD_WORDS_PER_BANK ENABLE_CNM=$ENABLE_CNM ENABLE_MATRIX_B_CACHE=$ENABLE_MATRIX_B_CACHE DMA_MAX_BURST_BEATS=$DMA_MAX_BURST_BEATS"
