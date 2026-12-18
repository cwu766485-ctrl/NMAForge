`uvm_analysis_imp_decl(_cov_axil)
`uvm_analysis_imp_decl(_cov_axi4)
`uvm_analysis_imp_decl(_cov_compute)

class nma_sw_validation_coverage extends uvm_component;
    `uvm_component_utils(nma_sw_validation_coverage)

    uvm_analysis_imp_cov_axil    #(ai_axil_item, nma_sw_validation_coverage)           axil_imp;
    uvm_analysis_imp_cov_axi4    #(ai_axi4_observed_item, nma_sw_validation_coverage)  axi4_imp;
    uvm_analysis_imp_cov_compute #(ai_compute_cluster_obs, nma_sw_validation_coverage) compute_imp;

    // Sampled state variables
    bit sample_opcode, sample_error;
    bit [3:0]  cov_err_code;
    bit [7:0]  cov_opcode;
    bit [2:0]  cov_dtype;      // 0:INT8, 1:FP16, 2:BF16, 3:SFU/Q15, 4:CNN, 5:KV, 6:DMA
    bit [2:0]  cov_engine;
    bit        cov_dma_active;
    bit [1:0]  cov_exec_state; // 0:idle, 1:busy, 2:cplq_full, 3:abort
    bit        cov_reset;
    bit        cov_backpressure;
    bit [1:0]  cov_queue_depth; // 0:idle, 1:single, 2:multi

    covergroup sw_val_cg;
        option.per_instance = 1;

        cp_error_code: coverpoint cov_err_code iff (sample_error) {
            bins ok       = {4'd0};
            bins cfg      = {4'd1};
            bins op       = {4'd2};
            bins abort    = {4'd3};
            bins watchdog = {4'd4};
            bins fetch    = {4'd6};
            bins desc     = {4'd7};
            bins empty_q  = {4'd8};
            bins cpl_full = {4'd9};
            bins prot     = {4'd10};
            bins dep_to   = {4'd12};
        }

        cp_opcode: coverpoint cov_opcode iff (sample_opcode) {
            bins int8_scalar[] = {8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15};
            bins cnn_lb[]      = {8'h16, 8'h17};
            bins cnm[]         = {8'h20, 8'h21};
            bins matrix[]      = {8'h30, 8'h31, 8'h52};
            bins sfu[]         = {8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37, 8'h38, 8'h39};
            bins macro_ops[]   = {8'h40, 8'h41, 8'h42};
            bins kv_ops[]      = {8'h43, 8'h44};
            bins fp_ops[]      = {8'h50, 8'h51};
            bins qdma[]        = {8'h60};
        }

        cp_dtype: coverpoint cov_dtype iff (sample_opcode) {
            bins dt_int8  = {3'd0};
            bins dt_fp16  = {3'd1};
            bins dt_bf16  = {3'd2};
            bins dt_sfu   = {3'd3};
            bins dt_cnn   = {3'd4};
            bins dt_kv    = {3'd5};
            bins dt_dma   = {3'd6};
        }

        cp_engine: coverpoint cov_engine iff (sample_opcode) {
            bins eng[] = {[0:7]};
        }

        cp_dma_active: coverpoint cov_dma_active;
        cp_exec_state: coverpoint cov_exec_state;
        cp_reset:      coverpoint cov_reset;
        cp_bp:         coverpoint cov_backpressure;
        cp_qdepth:     coverpoint cov_queue_depth;

        cx_opcode_x_dtype: cross cp_opcode, cp_dtype {
            ignore_bins impossible = cx_opcode_x_dtype with (
                ((cp_opcode == 8'h50) && (cp_dtype != 3'd2)) ||
                ((cp_opcode == 8'h51) && (cp_dtype != 3'd1)) ||
                ((cp_opcode == 8'h60) && (cp_dtype != 3'd6))
            );
        }
        cx_engine_x_dma:      cross cp_engine, cp_dma_active;
        cx_reset_x_exec:      cross cp_reset, cp_exec_state;
        cx_qdepth_x_bp:       cross cp_qdepth, cp_bp;
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        axil_imp    = new("axil_imp", this);
        axi4_imp    = new("axi4_imp", this);
        compute_imp = new("compute_imp", this);
        sw_val_cg   = new();
    endfunction

    function automatic bit [2:0] dtype_for_op(bit [7:0] op);
        if (op == 8'h51) return 3'd1;
        if (op == 8'h50) return 3'd2;
        if (op >= 8'h32 && op <= 8'h39) return 3'd3;
        if (op == 8'h16 || op == 8'h17) return 3'd4;
        if (op == 8'h43 || op == 8'h44) return 3'd5;
        if (op == 8'h60) return 3'd6;
        return 3'd0;
    endfunction

    function automatic bit [2:0] eng_for_op(bit [7:0] op);
        if (op == 8'h50 || op == 8'h51) return 3'd1;
        if (op == 8'h20 || op == 8'h21) return 3'd2;
        if (op == 8'h30 || op == 8'h31 || op == 8'h52 || op == 8'h53) return 3'd3;
        if (op >= 8'h32 && op <= 8'h3b) return 3'd4;
        if (op == 8'h16 || op == 8'h17) return 3'd5;
        if (op == 8'h43 || op == 8'h44) return 3'd6;
        if (op == 8'h60) return 3'd7;
        return 3'd0;
    endfunction

    function void write_cov_axil(ai_axil_item tr);
        if (tr == null) return;
    endfunction

    function void write_cov_axi4(ai_axi4_observed_item tr);
        if (tr == null) return;
        // Direct DMA is observed by dma_busy; address traffic alone does not
        // identify a queued DMA opcode (ID 0 belongs to descriptor fetch).
    endfunction

    function void write_cov_compute(ai_compute_cluster_obs obs);
        if (obs == null) return;
        sample_opcode = !obs.reset_active && obs.launch_valid;
        sample_error = !obs.reset_active && (obs.event_valid || obs.completion_start);
        cov_reset = obs.reset_active;
        cov_dma_active = obs.dma_busy && !obs.reset_active;
        cov_exec_state = obs.abort_active ? 2'd3 :
                         obs.cplq_full    ? 2'd2 :
                         (obs.core_busy || obs.processor_busy || obs.dma_busy) ? 2'd1 : 2'd0;
        cov_backpressure = obs.engine_backpressure || obs.axi_backpressure;
        cov_queue_depth = (obs.cmdq_depth >= 2) ? 2'd2 :
                          (obs.cmdq_depth == 1) ? 2'd1 : 2'd0;
        if (sample_opcode) begin
            cov_opcode = obs.launch_op;
            cov_dtype = dtype_for_op(obs.launch_op);
            cov_engine = eng_for_op(obs.launch_op);
        end
        if (sample_error)
            cov_err_code = obs.completion_start ? obs.completion_error_code :
                           obs.event_error ? obs.event_error_code : 4'd0;
        sw_val_cg.sample();
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("SW_VAL_COVERAGE",
            $sformatf("[SW_VAL_COVERAGE] sw_val_cg=%.2f%%", sw_val_cg.get_coverage()),
            UVM_LOW)
    endfunction
endclass
