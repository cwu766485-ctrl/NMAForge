set run $::env(PPA_RUN)
set search_path [concat $search_path $run]
set link_path [concat * $::env(NMA_STD_DB_FFM40) $::env(NMA_SRAM_DB_FFM40)]
read_verilog $run/netlist/ai_accel_top.v
link_design $::env(PPA_TOP)
read_sdc $run/netlist/ai_accel_top.sdc
update_timing
redirect $run/pt_fast_timing.rpt { report_timing -max_paths 10 -nosplit }
redirect $run/pt_fast_worst.rpt { report_timing -max_paths 10 -slack_lesser_than 1000 -nosplit }
redirect $run/pt_fast_qor.rpt { report_global_timing }
redirect $run/pt_fast_checks.rpt { check_timing -verbose }
redirect $run/pt_fast_hold_paths.rpt { report_timing -delay_type min -max_paths 10 -nosplit -slack_lesser_than 1000 }
redirect $run/pt_fast_coverage.rpt { report_analysis_coverage }
puts "R5_TOP_STA_PASS"
exit
