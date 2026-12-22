set run $::env(PPA_RUN)
set search_path [concat $search_path $run]
set link_path [concat * $::env(NMA_STD_DB_FFM40) $::env(NMA_SRAM_DB_FFM40)]
read_verilog $run/netlist.v
link_design $::env(PPA_TOP)
read_sdc $run/constraints.sdc
update_timing
redirect $run/pt_fast_timing.rpt { report_timing -max_paths 10 -nosplit }
redirect $run/pt_fast_worst.rpt { report_timing -max_paths 10 -slack_lesser_than 1000 -nosplit }
redirect $run/pt_fast_qor.rpt { report_global_timing }
redirect $run/pt_fast_checks.rpt { check_timing -verbose }
puts "R4_STA_PASS"
exit
