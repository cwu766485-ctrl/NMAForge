set repo $::env(WT)
set out $::env(PPA_RUN)
set top ai_tensor_sfu_core
set corner SS125
set mode $::env(FUSION)
set_app_var target_library $::env(NMA_STD_DB_SS125)
set_app_var synthetic_library [list dw_foundation.sldb]
set_app_var link_library [concat * $target_library $::env(NMA_SRAM_DB_SS125) $synthetic_library]
set_app_var alib_library_analysis_path $out/alib
set_host_options -max_cores 2
define_design_lib WORK -path $out/WORK
set rtl [list $repo/rtl/compute/common/ai_unsigned_divider.v $repo/rtl/compute/common/ai_integer_sqrt.v $repo/rtl/compute/sfu/ai_tensor_sfu_math.v $repo/asic/syn/rtl/ai_sram_1rw_asic.v $::env(NMA_SRAM_WRAPPER) $::env(OUT)/module_src/ai_tensor_sfu_stream.v $::env(OUT)/module_src/ai_tensor_sfu_core.v]
if {![analyze -format sverilog $rtl]} {exit 2}
if {![elaborate $top -parameters ENABLE_SFU_GELU_RQ=$mode]} {exit 3}
if {![link]} {exit 4}
check_design
create_clock -period 4.0 [get_ports clk]
set_clock_uncertainty 0.1 [get_clocks clk]
set_input_delay 0.4 -clock clk [remove_from_collection [all_inputs] [get_ports clk]]
set_output_delay 0.4 -clock clk [all_outputs]
set_false_path -from [get_ports resetn]
set_load 0.01 [all_outputs]
compile_ultra
redirect $out/area.rpt {report_area -hierarchy}
redirect $out/timing.rpt {report_timing -max_paths 10 -nosplit}
redirect $out/qor.rpt {report_qor}
set f [open $out/registers.txt w]
puts $f "registers=[sizeof_collection [all_registers -edge_triggered -cells]]"
close $f
write -format verilog -hierarchy -output $out/netlist.v
write_sdc $out/constraints.sdc
puts "R4_OOC_PASS mode=$mode"
exit
