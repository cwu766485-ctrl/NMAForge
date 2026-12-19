# Run in an XSCT/HSI environment compatible with the generated XSA.
# Explicit inputs, fresh build. Never substitute old XSA or BSP.
set here [file normalize [file dirname [info script]]]
source [file join $here ../scripts/spad_config.tcl]
set repo [file normalize [file join $here ../../..]]
foreach key {NMAFORGE_XSA NMAFORGE_SW_BUILD NMAFORGE_MODEL_DIR} {
    if {![info exists ::env($key)]} {error "Missing $key"}
}
set xsa [file normalize $::env(NMAFORGE_XSA)]
set out [file normalize $::env(NMAFORGE_SW_BUILD)]
set model [file normalize $::env(NMAFORGE_MODEL_DIR)]
if {![file isfile $xsa] || ![file isfile [file join $model model_fixture.h]]} {error "Missing XSA or generated fixture"}
if {[file exists $out]} {error "Use a new output directory"}
file mkdir $out
hsi::open_hw_design $xsa
set fsbl "$out/fsbl"
hsi::create_sw_design rc_fsbl -proc psu_cortexa53_0 -os standalone -app zynqmp_fsbl
hsi::generate_app -sw rc_fsbl -dir $fsbl -app zynqmp_fsbl -compile
hsi::close_sw_design rc_fsbl
file copy "$fsbl/executable.elf" "$out/cimforge_fsbl.elf"
set names {01_ps_hello 02_ddr_test 03_nma_probe 04_nma_compute 05_nma_dma 06_nma_irq 07_nma_models nma_v111_full_demo}
set stage 0
foreach name $names {
    incr stage
    set app "$out/$name"
    hsi::create_sw_design rc_app_${stage} -proc psu_cortexa53_0 -os standalone -app empty_application
    hsi::generate_app -sw rc_app_${stage} -dir $app -app empty_application
    hsi::close_sw_design rc_app_${stage}
    # HSI empty_application layout differs between tool releases. Locate the
    # generated linker and Makefile before copying sources to its source dir.
    set linker "$app/lscript.ld"
    set src $app
    if {![file isfile $linker] && [file isfile "$app/src/lscript.ld"]} {set linker "$app/src/lscript.ld"; set src "$app/src"}
    if {![file isfile $linker] || ![file isfile "$app/Makefile"]} {error "Unexpected generated application layout: $name"}
    if {$stage == 1} {
        file copy "$repo/sw/baremetal/phase12/nma_rc_hello.c" "$src/rc_stage.c"
    } else {
        foreach f [glob -nocomplain "$repo/sw/include/*.h"] {file copy -force $f $src}
        foreach f [glob -nocomplain "$repo/sw/hal/xilinx/*.[ch]"] {file copy -force $f $src}
        foreach dir {driver golden runtime operators models benchmark} {
            foreach f [glob -nocomplain "$repo/sw/$dir/*.c"] {file copy -force $f $src}
        }
        file copy -force "$repo/sw/baremetal/phase12/model_image.h" "$model/model_fixture.h" $src
        set f [open "$src/nma_fpga_config.h" w]
        puts $f "#define NMA_FPGA_MMIO_BASE ${MMIO_BASE}u\n#define NMA_FPGA_HW_VERSION ${HW_VERSION}u\n#define NMA_FPGA_SPAD_BYTES_EXPECTED ${SPAD_BYTES}u\n#define NMA_FPGA_CNM ${ENABLE_CNM}u\n#define NMA_FPGA_PL_FREQ_HZ ${PL_FREQ_MHZ}000000ULL"
        close $f
        set f [open "$src/rc_stage.c" w]
        puts $f "#define RC_STAGE $stage"
        set in [open "$repo/sw/baremetal/phase12/nma_rc_app.c" r]; puts $f [read $in]; close $in; close $f
    }
    # Reserve low DDR and enforce a sub-4GiB DDR segment using actual generated
    # memory geometry. Do not invent a PS memory range if it is absent.
    set f [open $linker r];set ld [read $f];close $f
    if {![regexp {psu_ddr_0_MEM_0\s*:\s*ORIGIN\s*=\s*(0x[0-9A-Fa-f]+)\s*,\s*LENGTH\s*=\s*(0x[0-9A-Fa-f]+)} $ld match origin length]} {error "XSA linker DDR region unavailable"}
    set start [expr {max($origin,0x100000)}];set end [expr {min($origin+$length,0x100000000)}]
    if {$end-$start < 0x02000000} {error "Insufficient XSA DDR window"}
    set ld [string map [list $match [format "psu_ddr_0_MEM_0 : ORIGIN = 0x%x, LENGTH = 0x%x" $start [expr {$end-$start}]]] $ld]
    if {![regsub {_HEAP_SIZE\s*=\s*defined\(_HEAP_SIZE\)\s*\?\s*_HEAP_SIZE\s*:\s*0x[0-9A-Fa-f]+;} $ld {_HEAP_SIZE = defined(_HEAP_SIZE) ? _HEAP_SIZE : 0x800000;} ld]} {error "Heap setting missing"}
    if {![regsub {_STACK_SIZE\s*=\s*defined\(_STACK_SIZE\)\s*\?\s*_STACK_SIZE\s*:\s*0x[0-9A-Fa-f]+;} $ld {_STACK_SIZE = defined(_STACK_SIZE) ? _STACK_SIZE : 0x100000;} ld]} {error "Stack setting missing"}
    set f [open $linker w];puts -nonewline $f $ld;close $f
    set f [open "$app/Makefile" a]; puts $f {LDFLAGS += -Wl,-Map,rc_link.map}; close $f
    if {[catch {exec make -C $app all 2>@1} log]} {puts $log;error "$name build failed"};puts $log
    file copy "$app/executable.elf" "$out/$name.elf"
    file copy $linker "$out/$name.ld"
    if {![file isfile "$app/rc_link.map"]} {error "Link map missing: $name"}
    file copy "$app/rc_link.map" "$out/$name.map"
}
hsi::close_hw_design [hsi::current_hw_design]
exit
