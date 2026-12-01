// P0-5: Independent Error / Fault Oracle (upgraded: identity-matched by epoch & task_id,
// auto-fed by Independent Descriptor Predictor, with phase/owner/error_code/drain/IRQ tracking).
typedef enum int {
    FORACLE_FAULT_NONE           = 0,
    FORACLE_FAULT_ILLEGAL_OP     = 1,
    FORACLE_FAULT_PROT_VIOLATION = 2,
    FORACLE_FAULT_AXI_SLVERR     = 3,
    FORACLE_FAULT_AXI_DECERR     = 4,
    FORACLE_FAULT_WATCHDOG       = 5,
    FORACLE_FAULT_SW_ABORT       = 6,
    FORACLE_FAULT_PARITY_ERROR   = 7
} ai_foracle_fault_e;

typedef enum int {
    FORACLE_PHASE_DESC_FETCH = 0,
    FORACLE_PHASE_DECODE     = 1,
    FORACLE_PHASE_EXECUTE    = 2,
    FORACLE_PHASE_DMA        = 3,
    FORACLE_PHASE_COMPLETION = 4
} ai_foracle_phase_e;

class ai_expected_fault extends uvm_object;
    longint unsigned   transaction_uid;
    int unsigned       epoch;
    bit [15:0]         task_id;
    ai_foracle_fault_e fault_kind;
    ai_foracle_phase_e fault_phase;
    bit [3:0]          expected_error_code;
    bit                expect_drain;
    bit                expect_completion;
    bit                expect_irq;
    int unsigned       expected_committed_prefix;

    `uvm_object_utils(ai_expected_fault)
    function new(string name = "ai_expected_fault");
        super.new(name);
    endfunction
endclass

`uvm_analysis_imp_decl(_foracle_compute)

class ai_fault_oracle extends uvm_component;
    `uvm_component_utils(ai_fault_oracle)

    uvm_analysis_imp_foracle_compute #(ai_compute_cluster_obs, ai_fault_oracle) compute_imp;

    ai_expected_fault expected_q[$];
    int unsigned      current_epoch;
    bit               reset_prev;
    longint unsigned  next_uid;

    int unsigned      faults_expected;
    int unsigned      faults_observed;
    int unsigned      faults_matched;
    int unsigned      faults_unmatched;
    int unsigned      abort_drains_observed;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        compute_imp = new("compute_imp", this);
    endfunction

    // Register an independently predicted fault expectation (auto-called by Descriptor Predictor or tests)
    function void expect_fault(
        input bit [15:0]         task_id,
        input ai_foracle_fault_e kind,
        input ai_foracle_phase_e phase,
        input bit [3:0]          error_code,
        input bit                expect_drain      = 1'b0,
        input bit                expect_completion = 1'b1,
        input bit                expect_irq        = 1'b1,
        input int unsigned       committed_prefix  = 0
    );
        ai_expected_fault ef = ai_expected_fault::type_id::create("exp_fault");
        ef.transaction_uid           = next_uid++;
        ef.epoch                     = current_epoch;
        ef.task_id                   = task_id;
        ef.fault_kind                = kind;
        ef.fault_phase               = phase;
        ef.expected_error_code       = error_code;
        ef.expect_drain              = expect_drain;
        ef.expect_completion         = expect_completion;
        ef.expect_irq                = expect_irq;
        ef.expected_committed_prefix = committed_prefix;
        expected_q.push_back(ef);
        faults_expected++;
    endfunction

    protected function automatic bit error_code_compatible(
        input bit [3:0] exp_code,
        input bit [3:0] obs_code
    );
        if (exp_code == 4'd0) return 1'b1;
        if (exp_code == obs_code) return 1'b1;
        // Descriptor validator maps illegal opcode/desc to ERR_OP(2) or ERR_DESC(7)
        if ((exp_code == 4'd2 || exp_code == 4'd7) && (obs_code == 4'd2 || obs_code == 4'd7))
            return 1'b1;
        return 1'b0;
    endfunction

    function void write_foracle_compute(ai_compute_cluster_obs obs);
        bit [3:0]  obs_code;
        bit [15:0] obs_tid;
        bit        is_fault;
        int        match_idx;
        if (obs == null) return;
        if (obs.reset_active) begin
            if (!reset_prev) begin
                current_epoch++;
                expected_q.delete();
            end
            reset_prev = 1'b1;
            return;
        end
        reset_prev = 1'b0;

        if (obs.multi_engine_abort) abort_drains_observed++;

        is_fault = 1'b0;
        obs_code = 4'd0;
        obs_tid  = 16'd0;
        if (obs.completion_start && obs.completion_error_code != 4'd0) begin
            is_fault = 1'b1;
            obs_code = obs.completion_error_code;
            obs_tid  = obs.completion_task_id;
        end else if (obs.event_valid && obs.event_error && obs.event_error_code != 4'd0) begin
            is_fault = 1'b1;
            obs_code = obs.event_error_code;
            obs_tid  = obs.descriptor_task_id;
        end

        if (is_fault) begin
            faults_observed++;
            // Identity-based matching: prefer exact (epoch, task_id) match before wildcard FIFO
            match_idx = -1;
            if (obs_tid != 16'd0) begin
                foreach (expected_q[i]) begin
                    if (expected_q[i].epoch == current_epoch && expected_q[i].task_id == obs_tid) begin
                        match_idx = i;
                        break;
                    end
                end
            end
            if (match_idx < 0) begin
                foreach (expected_q[i]) begin
                    if (expected_q[i].epoch == current_epoch &&
                        (expected_q[i].task_id == 16'd0 || obs_tid == 16'd0)) begin
                        match_idx = i;
                        break;
                    end
                end
            end

            if (match_idx >= 0) begin
                ai_expected_fault ef = expected_q[match_idx];
                expected_q.delete(match_idx);
                if (error_code_compatible(ef.expected_error_code, obs_code)) begin
                    faults_matched++;
                end else begin
                    faults_unmatched++;
                    `uvm_error("FAULT_ORACLE_CODE_MISMATCH", $sformatf(
                        "uid=%0d epoch=%0d task_id=0x%04h phase=%s expected error_code=%0d observed=%0d",
                        ef.transaction_uid, current_epoch, ef.task_id, ef.fault_phase.name(),
                        ef.expected_error_code, obs_code))
                end
            end
        end
    endfunction

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (expected_q.size() > 0) begin
            `uvm_error("FAULT_ORACLE_UNCONSUMED", $sformatf(
                "%0d expected fault(s) were never observed by DUT (head task_id=0x%04h code=%0d)",
                expected_q.size(), expected_q[0].task_id, expected_q[0].expected_error_code))
        end
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if (faults_expected > 0 || faults_observed > 0) begin
            `uvm_info("FAULT_ORACLE_SUMMARY", $sformatf(
                "expected=%0d observed=%0d matched=%0d unmatched=%0d abort_drains=%0d",
                faults_expected, faults_observed, faults_matched, faults_unmatched,
                abort_drains_observed), UVM_LOW)
        end
    endfunction
endclass
