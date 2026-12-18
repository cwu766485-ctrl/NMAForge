source [file join [file dirname [info script]] spad_config.tcl]
# Generate XSA-matched A53 FSBL and compile the unified NMAForge V1.11
# bare-metal application (driver + runtime + operators + Tiny GPT-2 + Tiny ViT + benchmark).

set SCRIPT_DIR [file normalize [file dirname [info script]]]
set FPGA_DIR [file normalize "$SCRIPT_DIR/.."]
set REPO_ROOT [file normalize "$FPGA_DIR/../.."]
set XSA_FILE "$FPGA_DIR/build/board/cimforge_board.xsa"
set OUTPUT_DIR "$FPGA_DIR/build/baremetal_v111"
if {[info exists ::env(NMAFORGE_XSA)]} {
    set XSA_FILE [file normalize $::env(NMAFORGE_XSA)]
} elseif {[info exists ::env(CIMFORGE_XSA)]} {
    set XSA_FILE [file normalize $::env(CIMFORGE_XSA)]
}
if {[info exists ::env(NMAFORGE_SW_BUILD)]} {
    set OUTPUT_DIR [file normalize $::env(NMAFORGE_SW_BUILD)]
}
if {![file exists $XSA_FILE]} {
    error "NMAForge board XSA not found: $XSA_FILE"
}

set PL_FREQ_MHZ [expr {[info exists ::env(NMAFORGE_PL_FREQ_MHZ)] ? $::env(NMAFORGE_PL_FREQ_MHZ) : 200}]

file mkdir $OUTPUT_DIR
hsi::open_hw_design $XSA_FILE

hsi::create_sw_design nma_v111_sw -proc psu_cortexa53_0 \
    -os standalone -app empty_application
hsi::generate_app -sw nma_v111_sw -dir "$OUTPUT_DIR/app" \
    -app empty_application
hsi::close_sw_design nma_v111_sw

hsi::create_sw_design cimforge_fsbl_sw -proc psu_cortexa53_0 \
    -os standalone -app zynqmp_fsbl
hsi::generate_app -sw cimforge_fsbl_sw -dir "$OUTPUT_DIR/fsbl" \
    -app zynqmp_fsbl -compile
hsi::close_sw_design cimforge_fsbl_sw

hsi::close_hw_design [hsi::current_hw_design]

set app_dir "$OUTPUT_DIR/app"
set src_dir "$app_dir/src"
file mkdir $src_dir

# Copy V1.11 C stack into src/ so the BSP Makefile builds them together.
set v111_headers [glob -nocomplain "$REPO_ROOT/sw/include/*.h"]
foreach h $v111_headers {
    file copy -force $h $src_dir
}
file copy -force "$REPO_ROOT/sw/hal/xilinx/nma_hal_xilinx.h" $src_dir

set v111_sources [list \
    "$REPO_ROOT/sw/driver/nma_driver.c" \
    "$REPO_ROOT/sw/hal/xilinx/nma_hal_xilinx.c" \
    "$REPO_ROOT/sw/golden/nma_golden.c" \
    "$REPO_ROOT/sw/runtime/nma_layout.c" \
    "$REPO_ROOT/sw/runtime/nma_spad_alloc.c" \
    "$REPO_ROOT/sw/runtime/nma_runtime.c" \
    "$REPO_ROOT/sw/operators/nma_ops_matrix.c" \
    "$REPO_ROOT/sw/operators/nma_ops_fp.c" \
    "$REPO_ROOT/sw/operators/nma_ops_cnn.c" \
    "$REPO_ROOT/sw/operators/nma_ops_sfu.c" \
    "$REPO_ROOT/sw/operators/nma_ops_kv.c" \
    "$REPO_ROOT/sw/operators/nma_ops_transformer.c" \
    "$REPO_ROOT/sw/models/nma_model_tiny_gpt2.c" \
    "$REPO_ROOT/sw/models/nma_model_tiny_vit.c" \
    "$REPO_ROOT/sw/benchmark/nma_cpu_baseline.c" \
    "$REPO_ROOT/sw/benchmark/nma_benchmark.c" \
    "$REPO_ROOT/sw/baremetal/nma_v111_fpga_app.c" \
]
foreach s $v111_sources {
    if {![file exists $s]} {
        error "Missing V1.11 C source: $s"
    }
    file copy -force $s $src_dir
}

# Write build configuration header for bare-metal app
set cfg_fd [open "$src_dir/nma_fpga_config.h" w]
puts $cfg_fd "#ifndef NMA_FPGA_CONFIG_H"
puts $cfg_fd "#define NMA_FPGA_CONFIG_H"
puts $cfg_fd "#define NMA_FPGA_SPAD_BYTES_EXPECTED ${SPAD_BYTES}u"
puts $cfg_fd "#define NMA_FPGA_PL_FREQ_HZ (${PL_FREQ_MHZ}000000ULL)"
puts $cfg_fd "#endif"
close $cfg_fd

# Adjust linker script: keep all code/data/buffers below 4 GiB, reserve 64 MiB heap & 4 MiB stack.
set linker_file "$app_dir/lscript.ld"
set linker_fd [open $linker_file r]
set linker_text [read $linker_fd]
close $linker_fd
set old_region {psu_ddr_0_MEM_0 : ORIGIN = 0x0, LENGTH = 0x7FF00000}
set new_region {psu_ddr_0_MEM_0 : ORIGIN = 0x100000, LENGTH = 0x7FE00000}
if {[string first $old_region $linker_text] >= 0} {
    set linker_text [string map [list $old_region $new_region] $linker_text]
}
regsub {_HEAP_SIZE\s*=\s*defined\(_HEAP_SIZE\)\s*\?\s*_HEAP_SIZE\s*:\s*0x[0-9A-Fa-f]+;} $linker_text "_HEAP_SIZE = defined(_HEAP_SIZE) ? _HEAP_SIZE : 0x04000000;" linker_text
regsub {_STACK_SIZE\s*=\s*defined\(_STACK_SIZE\)\s*\?\s*_STACK_SIZE\s*:\s*0x[0-9A-Fa-f]+;} $linker_text "_STACK_SIZE = defined(_STACK_SIZE) ? _STACK_SIZE : 0x00400000;" linker_text
set linker_fd [open $linker_file w]
puts -nonewline $linker_fd $linker_text
close $linker_fd

if {[catch {exec make -C $app_dir all CFLAGS=-O3\ -std=c11\ -DNMA_HAS_FPGA_CONFIG_H 2>@1} make_output]} {
    puts $make_output
    error "NMAForge V1.11 bare-metal application build failed"
}
puts $make_output
file copy -force "$app_dir/executable.elf" "$OUTPUT_DIR/nma_v111_fpga_app.elf"
file copy -force "$OUTPUT_DIR/fsbl/executable.elf" "$OUTPUT_DIR/cimforge_fsbl.elf"
exit
