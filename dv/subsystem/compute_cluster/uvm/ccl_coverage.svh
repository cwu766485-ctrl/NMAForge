// Functional coverage of the stand-alone cluster bench.
class ccl_coverage extends uvm_subscriber #(ccl_launch_item);
    `uvm_component_utils(ccl_coverage)
    uvm_analysis_imp_done #(ccl_done_item, ccl_coverage) done_imp;
    bit [7:0]    cov_op;
    int          cov_engine;
    int unsigned cov_ready_pct, cov_lat_max;
    bit          cov_single_grant;
    bit [3:0]    cov_err_code;
    int          cov_done_engine;
    bit [6:0]    cov_busy;
    fault_e      cov_fault;
    bp_phase_e   cov_phase;
    bit [7:0]    cov_all_op;

    covergroup cg_launch;
        option.per_instance = 1;
        cp_op: coverpoint cov_op {
            bins scalar[] = {8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15};
            bins conv[]   = {8'h16, 8'h17};
            bins cnm[]    = {8'h20, 8'h21};
            bins matrix[] = {8'h30, 8'h31, 8'h52, 8'h53};
            bins sfu[]    = {[8'h32:8'h39]};
            bins kv[]     = {8'h43, 8'h44};
            bins fp[]     = {8'h50, 8'h51};
            // macro opcodes reach the scalar engine and must be rejected (TP33)
            bins macro[]  = {8'h40, 8'h41, 8'h42};
            // 0x3a RESIDUAL_REQUANT and 0x3b TENSOR_REPACK are research opcodes:
            // not in the SPEC ABI and without a golden model
            ignore_bins research = {8'h3a, 8'h3b};
        }
        cp_engine: coverpoint cov_engine { bins e[] = {[0:6]}; }
        cp_ready: coverpoint cov_ready_pct { bins full = {100}; bins mid = {[50:99]}; bins low = {[1:49]}; }
        cp_lat: coverpoint cov_lat_max { bins product = {2}; bins fast = {1}; bins slow = {[3:16]}; }
        cp_grant: coverpoint cov_single_grant;
        cp_concurrency: coverpoint $countones(cov_busy) { bins idle = {0}; bins one = {1}; bins many = {[2:7]}; }
        cp_fault: coverpoint cov_fault;
        cp_phase: coverpoint cov_phase;
        // every opcode of the cluster, for the op x fault/phase crosses
        cp_all_op: coverpoint cov_all_op {
            bins op[] = {8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15, 8'h16, 8'h17, 8'h20, 8'h21,
                         8'h30, 8'h31, 8'h52, 8'h53, 8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37,
                         8'h38, 8'h39, 8'h43, 8'h44, 8'h50, 8'h51};
        }
        x_op_fault: cross cp_all_op, cp_fault {
            // reset drops the launch and config errors are covered per engine
            ignore_bins not_per_op = binsof(cp_fault) intersect {F_RESET, F_CONFIG};
        }
        x_op_phase: cross cp_all_op, cp_phase;
        x_engine_ready: cross cp_engine, cp_ready;
        x_engine_lat: cross cp_engine, cp_lat;
    endgroup

    covergroup cg_done;
        option.per_instance = 1;
        cp_engine: coverpoint cov_done_engine { bins e[] = {[0:6]}; }
        // fault classes the bench injects; Conv/KV report ERR_SPAD for both
        // protection and parity, the other engines separate the two
        cp_err: coverpoint cov_err_code {
            bins none = {0}; bins op = {2}; bins abort = {3}; bins watchdog = {4};
            bins parity = {5}; bins protection = {6}; bins spad = {7};
            bins other = {1, [8:15]};
        }
        x_engine_err: cross cp_engine, cp_err {
            ignore_bins other = binsof(cp_err.other);
            // ERR_OP: the scalar engine rejects opcodes it does not implement
            // (macro opcodes, TP33) and the absent CNM engine (ENABLE_CNM=0)
            // reports it; the other engines are selected only by their own opcodes
            ignore_bins op_not_cnm = binsof(cp_engine) intersect {1, [3:6]} &&
                                     binsof(cp_err) intersect {2};
            // with CNM built in, 0x20/0x21 always reach a real CNM engine
            ignore_bins op_cnm_present = binsof(cp_engine) intersect {CNM_PRESENT ? 2 : 99} &&
                                         binsof(cp_err) intersect {2};
            ignore_bins conv_kv_split = binsof(cp_engine) intersect {5, 6} &&
                                        binsof(cp_err) intersect {5, 6};
            ignore_bins no_spad_code = binsof(cp_engine) intersect {[0:4]} &&
                                       binsof(cp_err) intersect {7};
        }
    endgroup

    // REQ-PC-001: each of the 21 unordered engine pairs busy in the same
    // cycle; REQ-PC-005: two or more engines done in the same cycle, per pair.
    // Sampled every clock from the interface.
    int cov_pair;           // pair index 0..20, -1 when not applicable
    int unsigned cov_ndone;
    covergroup cg_pair_busy with function sample(int pair);
        option.per_instance = 1;
        cp_pair: coverpoint pair { bins p[] = {[0:20]}; }
    endgroup
    covergroup cg_pair_done with function sample(int pair, int unsigned ndone);
        option.per_instance = 1;
        cp_pair: coverpoint pair { bins p[] = {[0:20]}; }
        cp_ndone: coverpoint ndone { bins two = {2}; bins more = {[3:7]}; }
    endgroup
    int unsigned pair_busy_hits[21], pair_done_hits[21];
    static function int pair_index(int a, int b);  // a < b
        int idx = 0;
        for (int i = 0; i < a; i++) idx += 6 - i;
        return idx + (b - a - 1);
    endfunction

    virtual ccl_launch_if vif;
    function new(string name, uvm_component parent);
        super.new(name, parent);
        cg_launch = new();
        cg_done = new();
        cg_pair_busy = new();
        cg_pair_done = new();
        done_imp = new("done_imp", this);
    endfunction
    function void build_phase(uvm_phase phase);
        void'(uvm_config_db#(virtual ccl_launch_if)::get(this, "", "lif", vif));
    endfunction
    task run_phase(uvm_phase phase);
        if (vif == null) return;
        forever begin
            @(posedge vif.aclk);
            if (vif.aresetn !== 1'b1) continue;
            for (int a = 0; a < 7; a++)
                for (int b = a + 1; b < 7; b++) begin
                    int p = pair_index(a, b);
                    if (vif.engine_busy[a] === 1'b1 && vif.engine_busy[b] === 1'b1) begin
                        cg_pair_busy.sample(p); pair_busy_hits[p]++;
                    end
                    if (vif.engine_done[a] === 1'b1 && vif.engine_done[b] === 1'b1) begin
                        cg_pair_done.sample(p, $countones(vif.engine_done)); pair_done_hits[p]++;
                    end
                end
        end
    endtask
    function void write(ccl_launch_item t);
        cov_op = t.op; cov_engine = t.engine;
        cov_ready_pct = ccl_mem_pkg::ready_pct; cov_lat_max = ccl_mem_pkg::lat_max;
        cov_single_grant = ccl_mem_pkg::single_grant;
        cov_busy = (vif != null) ? vif.engine_busy : '0;
        cov_fault = (t.engine >= 0) ? launch_fault[t.engine] : F_NONE;
        cov_phase = bp_phase;
        cov_all_op = t.op;
        cg_launch.sample();
    endfunction
    function void write_done(ccl_done_item d);
        cov_done_engine = d.engine;
        cov_err_code = d.error ? d.error_code : 4'd0;
        cg_done.sample();
    endfunction
    function void report_phase(uvm_phase phase);
        int nb = 0, nd = 0;
        foreach (pair_busy_hits[i]) begin nb += (pair_busy_hits[i] != 0); nd += (pair_done_hits[i] != 0); end
        `uvm_info("CCL_COVERAGE", $sformatf("launch=%0.1f%% done=%0.1f%% pair_busy=%0d/21 pair_done=%0d/21",
            cg_launch.get_inst_coverage(), cg_done.get_inst_coverage(), nb, nd), UVM_LOW)
    endfunction
endclass
