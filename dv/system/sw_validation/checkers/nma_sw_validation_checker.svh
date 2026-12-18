`uvm_analysis_imp_decl(_sw_axil)
`uvm_analysis_imp_decl(_sw_axi4)
`uvm_analysis_imp_decl(_sw_compute)

class nma_sw_validation_checker extends uvm_component;
    `uvm_component_utils(nma_sw_validation_checker)

    uvm_analysis_imp_sw_axil    #(ai_axil_item, nma_sw_validation_checker)           axil_imp;
    uvm_analysis_imp_sw_axi4    #(ai_axi4_observed_item, nma_sw_validation_checker)  axi4_imp;
    uvm_analysis_imp_sw_compute #(ai_compute_cluster_obs, nma_sw_validation_checker) compute_imp;

    int unsigned axil_txns;
    int unsigned axi4_txns;
    int unsigned launches_seen;
    int unsigned completions_seen;
    int unsigned error_completions_seen;
    int unsigned resets_seen;
    bit          reset_prev;
    longint unsigned matrix_launch_macs;
    longint unsigned matrix_retired_macs;
    longint unsigned matrix_macs_by_task[bit[15:0]];
    int unsigned matrix_launches;
    int unsigned matrix_retired;


    function new(string name, uvm_component parent);
        super.new(name, parent);
        axil_imp    = new("axil_imp", this);
        axi4_imp    = new("axi4_imp", this);
        compute_imp = new("compute_imp", this);
    endfunction

    function void write_sw_axil(ai_axil_item tr);
        if (tr != null) axil_txns++;
    endfunction

    function void write_sw_axi4(ai_axi4_observed_item tr);
        if (tr != null) axi4_txns++;
    endfunction

    function void write_sw_compute(ai_compute_cluster_obs obs);
        if (obs == null) return;
        if (obs.reset_active && !reset_prev) resets_seen++;
        reset_prev = obs.reset_active;
        if (obs.reset_active) begin
            matrix_macs_by_task.delete();
            return;
        end
        // Observe the actual launched GEMM shape independently of the C runtime.
        // K is measured in packed INT8 words (four scalar multiplies per word).
        if (obs.launch_valid && obs.launch_op == 8'h30) begin
            longint unsigned macs = 64'(obs.launch_m) * obs.launch_n * obs.launch_k * 4;
            matrix_launch_macs += macs;
            matrix_launches++;
            matrix_macs_by_task[obs.launch_task_id] = macs;
        end
        if (obs.completion_start && matrix_macs_by_task.exists(obs.completion_task_id)) begin
            if (obs.completion_error_code == 0 && obs.completion_status == 1) begin
                matrix_retired_macs += matrix_macs_by_task[obs.completion_task_id];
                matrix_retired++;
            end
            matrix_macs_by_task.delete(obs.completion_task_id);
        end

        if (obs.launch_valid) launches_seen++;
        if (obs.completion_start) begin
            completions_seen++;
            if (obs.completion_status == 4'd2 || obs.completion_error_code != 4'd0)
                error_completions_seen++;
        end
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("SW_VAL_MATRIX_TELEMETRY",
            $sformatf("matrix_launches=%0d matrix_retired=%0d launch_shape_macs=%0d retired_shape_macs=%0d",
                      matrix_launches, matrix_retired, matrix_launch_macs, matrix_retired_macs), UVM_LOW)
        `uvm_info("SW_VAL_CHECKER",
            $sformatf("[SW_VAL_CHECKER_SUMMARY] axil=%0d axi4=%0d launches=%0d completions=%0d err_cpls=%0d resets=%0d",
                      axil_txns, axi4_txns, launches_seen, completions_seen,
                      error_completions_seen, resets_seen),
            UVM_LOW)
    endfunction
endclass
