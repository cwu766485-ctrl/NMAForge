set run $::env(PPA_RUN)
set corner $::env(PPA_CORNER)
set search_path [concat $search_path $run]
set link_path [concat * $::env(NMA_STD_DB_$corner) $::env(NMA_SRAM_DB_$corner)]
read_verilog $run/netlist.v
link_design $::env(PPA_TOP)
read_sdc $run/constraints.sdc
update_timing
redirect $run/path_${corner}_setup.rpt { report_timing -delay_type max -max_paths 10 -nosplit -slack_lesser_than 1000 }
redirect $run/path_${corner}_hold.rpt { report_timing -delay_type min -max_paths 10 -nosplit -slack_lesser_than 1000 }
redirect $run/path_${corner}_coverage.rpt { report_analysis_coverage }
exit
