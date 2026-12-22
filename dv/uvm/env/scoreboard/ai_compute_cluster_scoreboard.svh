`uvm_analysis_imp_decl(_compute_cluster)
class ai_compute_cluster_scoreboard extends uvm_component;
    `uvm_component_utils(ai_compute_cluster_scoreboard)
    uvm_analysis_imp_compute_cluster #(ai_compute_cluster_obs, ai_compute_cluster_scoreboard) analysis_export;

    typedef struct packed {
        bit [31:0] addr;
        bit [127:0] expected;
        bit [3:0] check_words;
        bit [3:0] banks;
        bit [6:0] engines;
        bit [2:0] client;
        bit [15:0] epoch;
        bit check_data;
        bit is_line;
    } pending_memory_read_t;

    typedef struct packed {
        bit [15:0] task_id;
        bit [7:0] opcode;
        bit task_id_valid;
        bit expects_completion;
        bit launch_seen;
        bit pred_valid;
        bit [31:0] pred_result;
        bit [31:0] pred_elements;
        int unsigned issue_sequence;
    } task_lifecycle_t;

    // Dual independent memory images (P0-2):
    // - model_byte        : Observed Memory (tracks actual accepted SPAD writes).
    // - expected_mem_byte : Expected Memory (updated ONLY by legal Host/DMA writes
    //                       and Independent Golden Model expected_writes[$], never
    //                       by DUT compute writes, preventing cross-op error propagation).
    bit [7:0] model_byte[longint unsigned];
    bit [7:0] expected_mem_byte[longint unsigned];
    ai_expected_result expected_by_seq[int unsigned];
    pending_memory_read_t pending_memory_reads[0:5][$];
    pending_memory_read_t pending_cnm_lane_reads[0:3][$];

    int unsigned observations;
    int unsigned busy_observations;
    int unsigned overlap_observations;
    int unsigned engine_done_events;
    int unsigned engine_error_events;
    int unsigned spad_responses;
    int unsigned accepted_reads;
    int unsigned orphan_responses;
    int unsigned reset_dropped_reads;
    int unsigned matrix_tag_responses;
    int unsigned cnm_tag_responses;
    int unsigned pending_reads[0:5];
    int unsigned cnm_pending_lane_reads[0:3];
    int unsigned cnm_lane_accepts[0:3];
    int unsigned cnm_lane_responses[0:3];
    int unsigned memory_model_writes;
    int unsigned memory_data_checks;
    int unsigned memory_data_mismatches;
    int unsigned memory_unknown_reads;
    int unsigned full_line_write_masks;
    int unsigned partial_line_write_masks;
    int unsigned zero_line_write_masks;
    int unsigned read_bank_hits[0:3];
    int unsigned read_engine_hits[0:6];
    int unsigned write_engine_hits[0:6];
    int unsigned memory_epoch;
    int unsigned stale_epoch_responses;
    int unsigned invalid_engine_done;
    int unsigned task_descriptors_seen;
    int unsigned task_launches_seen;
    int unsigned task_completions_started;
    int unsigned task_completions_retired;
    int unsigned task_completion_word_writes;
    int unsigned task_duplicate_descriptors;
    int unsigned task_unmatched_completions;
    int unsigned task_resets_abandoned;
    int unsigned task_partial_completions_reset;
    int unsigned task_tail_checks_reset;
    int unsigned task_epoch;
    int unsigned task_issue_sequence;
    int unsigned task_tail_commit_checks;
    int unsigned task_no_cpl_retired;
    int unsigned task_identity_launches_matched;
    int unsigned golden_result_checks;
    int unsigned golden_tensor_word_checks;
    int unsigned golden_skips;
    int unsigned macro_children_verified;
    bit          strict_golden_mode;
    ai_accel_reference_model ref_model;
    ai_golden_model_registry model_registry;
    ai_write_ledger          write_ledger;
    ai_descriptor_predictor  desc_predictor;
    int unsigned             engine_owner_seq[0:6];
    task_lifecycle_t task_queue[$];
    bit completion_record_active;
    bit completion_tail_check_pending;
    bit [31:0] completion_expected_addr;
    bit [31:0] completion_tail_at_start;
    bit [31:0] completion_expected_tail;
    bit [31:0] completion_tail_queue_size;
    bit [31:0] completion_expected_words[0:3];
    int unsigned completion_word_index;
    int unsigned completion_tail_wait_cycles;
    int unsigned active_completion_issue_sequence;
    bit [6:0] active_engine_seen;
    bit cnm_enabled = 1;
    bit cnm_reject_pending;
    bit reset_active_previous;
    string mutation_kind;
    bit mutation_caught;
    bit require_memory_traffic;

    function new(string name, uvm_component parent);
        int client;
        int lane;
        super.new(name, parent);
        require_memory_traffic = 1'b1;
        ref_model      = ai_accel_reference_model::type_id::create("ref_model");
        model_registry = ai_golden_model_registry::type_id::create("model_registry");
        write_ledger   = ai_write_ledger::type_id::create("write_ledger");
        analysis_export = new("analysis_export", this);
        for (client = 0; client < 6; client++) pending_reads[client] = 0;
        for (lane = 0; lane < 4; lane++) begin
            cnm_pending_lane_reads[lane] = 0;
            cnm_lane_accepts[lane] = 0;
            cnm_lane_responses[lane] = 0;
        end
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mutation_kind = "";
        mutation_caught = 1'b0;
        void'($value$plusargs("CL_MUTATION=%s", mutation_kind));
        void'(uvm_config_db#(bit)::get(this, "", "strict_golden_mode", strict_golden_mode));
        void'(uvm_config_db#(bit)::get(this, "", "cnm_enabled", cnm_enabled));
    endfunction

    function void note_mutation_caught(input string checker_name);
        if ((mutation_kind != "") && !mutation_caught) begin
            mutation_caught = 1'b1;
            `uvm_info("CLUSTER_MUTATION_CAUGHT", $sformatf(
                "mutation=%s checker=%s", mutation_kind, checker_name), UVM_LOW)
        end
    endfunction

    function automatic bit opcode_is_macro(input bit [7:0] opcode);
        return opcode inside {8'h40, 8'h41, 8'h42};
    endfunction

    function automatic int engine_index_for_opcode(input bit [7:0] op);
        case (op)
            8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15: return 0; // scalar
            8'h50, 8'h51:                             return 1; // fp
            8'h20, 8'h21:                             return 2; // cnm
            8'h30, 8'h31, 8'h52, 8'h53:               return 3; // matrix
            8'h32, 8'h33, 8'h34, 8'h35,
            8'h36, 8'h37, 8'h38, 8'h39, 8'h3c:               return 4; // sfu
            8'h16, 8'h17:                             return 5; // cnn
            8'h43, 8'h44:                             return 6; // kv
            default:                                  return -1;
        endcase
    endfunction

    function automatic bit [31:0] ring_next(
        input bit [31:0] pointer,
        input bit [31:0] queue_size
    );
        if (queue_size == 0) return pointer + 1;
        return (pointer >= queue_size - 1) ? 32'd0 : pointer + 1;
    endfunction

    function void capture_task_descriptor(ai_compute_cluster_obs obs);
        task_lifecycle_t item;
        int index;
        if (!obs.descriptor_done || obs.macro_child_fetch)
            return;
        if (opcode_is_macro(obs.descriptor_op) && !obs.legacy_queue_active)
            return;

        item = '0;
        item.task_id = obs.descriptor_task_id;
        item.opcode = obs.descriptor_op;
        item.task_id_valid = !obs.descriptor_error;
        item.expects_completion = (obs.cplq_size != 0);
        item.issue_sequence = task_issue_sequence++;
        foreach (task_queue[index]) begin
            if (item.task_id_valid && task_queue[index].task_id_valid &&
                task_queue[index].task_id == item.task_id) begin
                task_duplicate_descriptors++;
                note_mutation_caught("task_duplicate_descriptor");
                `uvm_error("TASK_DUPLICATE_DESCRIPTOR", $sformatf(
                    "epoch=%0d task_id=0x%04h issue_sequence=%0d already outstanding at sequence=%0d",
                    task_epoch, item.task_id, item.issue_sequence,
                    task_queue[index].issue_sequence))
            end
        end
        task_queue.push_back(item);
        task_descriptors_seen++;
    endfunction

    function void write_expected_word(
        input bit [31:0] addr,
        input bit [31:0] data,
        input bit [3:0] strobe
    );
        longint unsigned byte_addr;
        int b;
        byte_addr = longint'(addr & 32'hffff_fffc);
        for (b = 0; b < 4; b++) begin
            if (strobe[b])
                expected_mem_byte[byte_addr + b] = data[b*8 +: 8];
        end
    endfunction

    function automatic bit read_observed_word(
        input bit [31:0] addr,
        output bit [31:0] data
    );
        longint unsigned byte_addr;
        int b;
        byte_addr = longint'(addr & 32'hffff_fffc);
        data = 32'd0;
        for (b = 0; b < 4; b++) begin
            if (!model_byte.exists(byte_addr + b))
                return 1'b0;
            data[b*8 +: 8] = model_byte[byte_addr + b];
        end
        return 1'b1;
    endfunction

    function void match_task_launch(ai_compute_cluster_obs obs);
        int index;
        ai_expected_result exp;
        ai_expected_launch desc_exp;
        if (!obs.launch_valid) return;
        // P0-1: First cross-check against Independent 64B Descriptor Predictor (all-field comparison)
        desc_exp = (desc_predictor != null) ? desc_predictor.match_and_verify_launch(obs) : null;
        // Prefer exact (task_id + opcode) identity matching for concurrent
        // same-opcode tasks; fall back to opcode matching only when task_id is invalid.
        foreach (task_queue[index]) begin
            if (!task_queue[index].launch_seen &&
                !opcode_is_macro(task_queue[index].opcode) &&
                task_queue[index].opcode == obs.launch_op &&
                task_queue[index].task_id_valid &&
                task_queue[index].task_id == obs.launch_task_id) begin
                int eng_i = engine_index_for_opcode(obs.launch_op);
                if (eng_i >= 0 && eng_i < 7)
                    engine_owner_seq[eng_i] = task_queue[index].issue_sequence;
                task_queue[index].launch_seen = 1'b1;
                if (obs.launch_op == 8'h60) begin
                    // Queue DMA (0x60) writes SPAD/DDR via DMA client (client 4) and is
                    // verified end-to-end by ai_dma_predictor (Load, Store, and expand_i4).
                    task_launches_seen++;
                    task_identity_launches_matched++;
                    return;
                end
                if (desc_exp != null && desc_exp.legal) begin
                    // Feed INDEPENDENTLY decoded descriptor parameters to Modular Golden Registry
                    exp = model_registry.predict(
                        expected_mem_byte, desc_exp.task_id, desc_exp.opcode,
                        desc_exp.src0, desc_exp.src1, desc_exp.dst,
                        desc_exp.k_or_len, desc_exp.m_size, desc_exp.n_size, desc_exp.k_or_len,
                        desc_exp.shift, desc_exp.activation,
                        desc_exp.bias_base, desc_exp.bias_enable, desc_exp.flags,
                        desc_exp.aux0, desc_exp.src0_stride, desc_exp.src1_stride,
                        desc_exp.dst_stride,
                        32'(desc_exp.batch_count) * 32'(desc_exp.head_count));
                end else begin
                    exp = model_registry.predict(
                        expected_mem_byte, obs.launch_task_id, obs.launch_op,
                        obs.launch_src0, obs.launch_src1, obs.launch_dst,
                        obs.launch_length, obs.launch_m, obs.launch_n, obs.launch_k,
                        obs.launch_shift, obs.launch_activation,
                        obs.launch_bias_base, obs.launch_bias_enable, obs.launch_flags,
                        obs.launch_aux0, obs.launch_src0_stride, obs.launch_src1_stride);
                end
                if (exp.supported) begin
                    task_queue[index].pred_valid    = 1'b1;
                    task_queue[index].pred_result   = exp.completion_result;
                    task_queue[index].pred_elements = exp.element_count;
                    expected_by_seq[task_queue[index].issue_sequence] = exp;
                end else begin
                    golden_skips++;
                    if (strict_golden_mode) begin
                        `uvm_error("GOLDEN_STRICT_SKIP", $sformatf(
                            "Strict CRV mode forbids skipped prediction: task_id=0x%04h op=0x%02h reason=%s",
                            obs.launch_task_id, obs.launch_op, exp.skip_reason))
                    end
                end
                task_launches_seen++;
                task_identity_launches_matched++;
                return;
            end
        end
        foreach (task_queue[index]) begin
            if (!task_queue[index].launch_seen &&
                !opcode_is_macro(task_queue[index].opcode) &&
                task_queue[index].opcode == obs.launch_op &&
                !task_queue[index].task_id_valid) begin
                task_queue[index].launch_seen = 1'b1;
                task_launches_seen++;
                return;
            end
        end
        // Macro Orchestration Predictor (0x40/0x41/0x42):
        // Macro children execute sequentially under the active parent macro task.
        // Verify and commit the previous child's full-tensor output before predicting
        // the next child so chained macro pipelines see exact intermediate SPAD state,
        // and accumulate parent completion result (last child) & elements (sum).
        foreach (task_queue[index]) begin
            if (opcode_is_macro(task_queue[index].opcode)) begin
                int eng_i = engine_index_for_opcode(obs.launch_op);
                if (expected_by_seq.exists(task_queue[index].issue_sequence)) begin
                    verify_and_commit_full_tensor(
                        task_queue[index].issue_sequence,
                        task_queue[index].task_id,
                        task_queue[index].opcode);
                end
                if (eng_i >= 0 && eng_i < 7)
                    engine_owner_seq[eng_i] = task_queue[index].issue_sequence;
                if (desc_exp != null && desc_exp.legal) begin
                    exp = model_registry.predict(
                        expected_mem_byte, desc_exp.task_id, desc_exp.opcode,
                        desc_exp.src0, desc_exp.src1, desc_exp.dst,
                        desc_exp.k_or_len, desc_exp.m_size, desc_exp.n_size, desc_exp.k_or_len,
                        desc_exp.shift, desc_exp.activation,
                        desc_exp.bias_base, desc_exp.bias_enable, desc_exp.flags,
                        desc_exp.aux0, desc_exp.src0_stride, desc_exp.src1_stride,
                        desc_exp.dst_stride,
                        32'(desc_exp.batch_count) * 32'(desc_exp.head_count));
                end else begin
                    exp = model_registry.predict(
                        expected_mem_byte, obs.launch_task_id, obs.launch_op,
                        obs.launch_src0, obs.launch_src1, obs.launch_dst,
                        obs.launch_length, obs.launch_m, obs.launch_n, obs.launch_k,
                        obs.launch_shift, obs.launch_activation,
                        obs.launch_bias_base, obs.launch_bias_enable, obs.launch_flags,
                        obs.launch_aux0, obs.launch_src0_stride, obs.launch_src1_stride);
                end
                if (exp.supported) begin
                    task_queue[index].pred_valid     = 1'b1;
                    task_queue[index].pred_result    = exp.completion_result;
                    task_queue[index].pred_elements += exp.element_count;
                    expected_by_seq[task_queue[index].issue_sequence] = exp;
                    macro_children_verified++;
                end else begin
                    golden_skips++;
                    if (strict_golden_mode) begin
                        `uvm_error("GOLDEN_STRICT_SKIP", $sformatf(
                            "Strict CRV mode forbids skipped macro child prediction: parent=0x%04h child_tid=0x%04h op=0x%02h reason=%s",
                            task_queue[index].task_id, obs.launch_task_id, obs.launch_op, exp.skip_reason))
                    end
                end
                task_launches_seen++;
                return;
            end
        end
    endfunction

    function void verify_and_commit_full_tensor(input int unsigned seq_id, input bit [15:0] tid, input bit [7:0] op);
        ai_expected_result exp;
        ai_expected_mem_write_t wr;
        bit [31:0] actual_word;
        if (!expected_by_seq.exists(seq_id)) return;
        exp = expected_by_seq[seq_id];
        if (exp != null && exp.supported) begin
            // P0-4: Transaction-level Write Ledger check (catches missing writes even if stale memory matches!)
            write_ledger.verify_task_writes(task_epoch, seq_id, tid, op, 3'd2, exp.expected_writes);
            foreach (exp.expected_writes[w]) begin
                wr = exp.expected_writes[w];
                golden_tensor_word_checks++;
                if (!read_observed_word(wr.addr, actual_word)) begin
                    `uvm_error("GOLDEN_TENSOR_MISSING_WRITE", $sformatf(
                        "task_id=0x%04h op=0x%02h expected output word[%0d] at addr=0x%08h (exp=0x%08h) was not written to SPAD",
                        tid, op, w, wr.addr, wr.data))
                end else if (actual_word !== wr.data) begin
                    `uvm_error("GOLDEN_TENSOR_MISMATCH", $sformatf(
                        "task_id=0x%04h op=0x%02h output word[%0d] addr=0x%08h got=0x%08h exp=0x%08h",
                        tid, op, w, wr.addr, actual_word, wr.data))
                end
                // Commit independent Golden output to Expected Memory (never DUT output)
                write_expected_word(wr.addr, wr.data, wr.strb);
            end
        end
        expected_by_seq.delete(seq_id);
    endfunction

    // Compute data becomes visible at successful engine completion, which
    // may precede ordered CPLQ retirement. Commit the independently predicted
    // writes before predicting any dependent launch, checking the same exact
    // write ledger and full tensor while the producing owner is still known.
    function void commit_completed_engines(ai_compute_cluster_obs obs);
        for (int e = 0; e < 7; e++) begin
            if (obs.engine_done[e] && !obs.engine_error[e]) begin
                foreach (task_queue[index]) begin
                    if (task_queue[index].launch_seen &&
                        !opcode_is_macro(task_queue[index].opcode) &&
                        engine_index_for_opcode(task_queue[index].opcode) == e &&
                        task_queue[index].issue_sequence == engine_owner_seq[e]) begin
                        verify_and_commit_full_tensor(task_queue[index].issue_sequence,
                                                      task_queue[index].task_id,
                                                      task_queue[index].opcode);
                        break;
                    end
                end
            end
        end
    endfunction

    function void retire_no_completion_task(ai_compute_cluster_obs obs);
        task_lifecycle_t item;
        if (!obs.event_valid) return;
        if (task_queue.size() == 0) return;
        if (completion_record_active) return;
        if (task_queue[0].expects_completion) return;
        item = task_queue.pop_front();
        if (!obs.event_error && !opcode_is_macro(item.opcode) && !item.launch_seen) begin
            note_mutation_caught("task_completion_without_launch");
            `uvm_error("TASK_EVENT_WITHOUT_LAUNCH", $sformatf(
                "no-CPLQ successful task_id=0x%04h opcode=0x%02h retired without observed engine launch",
                item.task_id, item.opcode))
        end
        if (!obs.event_error && item.pred_valid) begin
            golden_result_checks++;
            verify_and_commit_full_tensor(item.issue_sequence, item.task_id, item.opcode);
        end else if (expected_by_seq.exists(item.issue_sequence)) begin
            expected_by_seq.delete(item.issue_sequence);
        end
        task_no_cpl_retired++;
    endfunction

    function void start_task_completion(ai_compute_cluster_obs obs);
        task_lifecycle_t item;
        if (!obs.completion_start) return;
        if (completion_record_active) begin
            `uvm_error("TASK_COMPLETION_OVERLAP", $sformatf(
                "new completion task_id=0x%04h started before issue_sequence=%0d committed",
                obs.completion_task_id, active_completion_issue_sequence))
            return;
        end
        if (task_queue.size() == 0) begin
            task_unmatched_completions++;
            `uvm_error("TASK_UNMATCHED_COMPLETION", $sformatf(
                "epoch=%0d completion task_id=0x%04h has no fetched descriptor",
                task_epoch, obs.completion_task_id))
            return;
        end

        item = task_queue[0];
        if (item.task_id_valid && item.task_id != obs.completion_task_id) begin
            note_mutation_caught("task_completion_owner");
            `uvm_error("TASK_COMPLETION_OWNER", $sformatf(
                "epoch=%0d issue_sequence=%0d descriptor task_id=0x%04h completion task_id=0x%04h",
                task_epoch, item.issue_sequence, item.task_id, obs.completion_task_id))
        end
        if (obs.completion_error_code == 0 && !opcode_is_macro(item.opcode) &&
            !item.launch_seen) begin
            note_mutation_caught("task_completion_without_launch");
            `uvm_error("TASK_COMPLETION_WITHOUT_LAUNCH", $sformatf(
                "successful task_id=0x%04h opcode=0x%02h has no observed engine launch",
                obs.completion_task_id, item.opcode))
        end

        completion_record_active = 1'b1;
        completion_word_index = 0;
        active_completion_issue_sequence = item.issue_sequence;
        completion_expected_addr = obs.completion_base + (obs.completion_index << 4);
        completion_tail_at_start = obs.cplq_tail;
        completion_tail_queue_size = obs.cplq_size;
        completion_expected_words[0] = {16'd0, obs.completion_task_id};
        completion_expected_words[1] = {24'd0, obs.completion_error_code,
                                        obs.completion_status};
        if (obs.completion_error_code == 0 && item.pred_valid) begin
            golden_result_checks++;
            if (obs.completion_result !== item.pred_result ||
                obs.completion_elements !== item.pred_elements) begin
                `uvm_error("GOLDEN_RESULT_MISMATCH", $sformatf(
                    "task_id=0x%04h op=0x%02h result/elements got=0x%08h/%0d exp=0x%08h/%0d",
                    obs.completion_task_id, item.opcode,
                    obs.completion_result, obs.completion_elements,
                    item.pred_result, item.pred_elements))
            end
            completion_expected_words[2] = item.pred_result;
            completion_expected_words[3] = item.pred_elements;
            verify_and_commit_full_tensor(item.issue_sequence, obs.completion_task_id, item.opcode);
        end else begin
            if (expected_by_seq.exists(item.issue_sequence))
                expected_by_seq.delete(item.issue_sequence);
            completion_expected_words[2] = obs.completion_result;
            completion_expected_words[3] = obs.completion_elements;
        end
        task_completions_started++;
    endfunction

    function void accept_task_completion_word(ai_compute_cluster_obs obs);
        bit [31:0] expected_addr;
        if (!(obs.request_client == 3'd1 && obs.selected_spad_valid &&
              obs.selected_spad_write && obs.selected_spad_ready))
            return;
        if (!completion_record_active) begin
            `uvm_error("TASK_ORPHAN_COMPLETION_WRITE", $sformatf(
                "completion client write has no active record addr=0x%08h data=0x%08h",
                obs.selected_spad_addr, obs.selected_spad_wdata))
            return;
        end
        if (completion_word_index >= 4) begin
            `uvm_error("TASK_COMPLETION_EXTRA_WORD", $sformatf(
                "completion issue_sequence=%0d wrote more than four words",
                active_completion_issue_sequence))
            return;
        end

        expected_addr = completion_expected_addr + (completion_word_index * 4);
        if (obs.selected_spad_addr !== expected_addr ||
            obs.selected_spad_wdata !== completion_expected_words[completion_word_index]) begin
            note_mutation_caught("task_completion_word");
            `uvm_error("TASK_COMPLETION_WORD", $sformatf(
                "issue_sequence=%0d word=%0d expected addr/data=0x%08h/0x%08h actual=0x%08h/0x%08h",
                active_completion_issue_sequence, completion_word_index,
                expected_addr, completion_expected_words[completion_word_index],
                obs.selected_spad_addr, obs.selected_spad_wdata))
        end
        if (obs.cplq_tail != completion_tail_at_start) begin
            note_mutation_caught("task_completion_early_tail");
            `uvm_error("TASK_COMPLETION_EARLY_TAIL", $sformatf(
                "CPLQ_TAIL changed before all four completion words issue_sequence=%0d start=%0d current=%0d",
                active_completion_issue_sequence, completion_tail_at_start,
                obs.cplq_tail))
        end
        completion_word_index++;
        task_completion_word_writes++;
    endfunction

    function void finish_task_completion(ai_compute_cluster_obs obs);
        task_lifecycle_t item;
        if (!obs.completion_done) return;
        if (!completion_record_active) begin
            `uvm_error("TASK_COMPLETION_DONE_ORPHAN", "completion writer done without an active task record")
            return;
        end
        if (completion_word_index != 4)
            `uvm_error("TASK_COMPLETION_WORD_COUNT", $sformatf(
                "issue_sequence=%0d completion writer done after %0d accepted words",
                active_completion_issue_sequence, completion_word_index))
        if (task_queue.size() == 0) begin
            `uvm_error("TASK_RETIRE_EMPTY", "completion writer retired with an empty task queue")
        end else begin
            item = task_queue.pop_front();
            if (item.issue_sequence != active_completion_issue_sequence)
                `uvm_error("TASK_RETIRE_ORDER", $sformatf(
                    "completion issue_sequence=%0d retired queue head=%0d",
                    active_completion_issue_sequence, item.issue_sequence))
        end
        completion_record_active = 1'b0;
        task_completions_retired++;
        completion_expected_tail = ring_next(completion_tail_at_start,
                                              completion_tail_queue_size);
        completion_tail_wait_cycles = 0;
        completion_tail_check_pending = 1'b1;
    endfunction

    function void check_task_tail_commit(ai_compute_cluster_obs obs);
        if (!completion_tail_check_pending) return;
        if (obs.cplq_tail == completion_expected_tail) begin
            completion_tail_check_pending = 1'b0;
            task_tail_commit_checks++;
        end else if (obs.cplq_tail != completion_tail_at_start) begin
            note_mutation_caught("task_completion_tail");
            `uvm_error("TASK_COMPLETION_TAIL", $sformatf(
                "expected CPLQ_TAIL=%0d after four writes, observed=%0d",
                completion_expected_tail, obs.cplq_tail))
            completion_tail_check_pending = 1'b0;
        end else begin
            completion_tail_wait_cycles++;
            if (completion_tail_wait_cycles > 3) begin
                `uvm_error("TASK_COMPLETION_TAIL_STUCK", $sformatf(
                    "CPLQ_TAIL did not advance to %0d after completion commit",
                    completion_expected_tail))
                completion_tail_check_pending = 1'b0;
            end
        end
    endfunction

    function automatic bit [31:0] read_model_word(
        input bit [31:0] addr,
        output bit known
    );
        bit [31:0] word_value;
        longint unsigned byte_addr;
        int byte_lane;
        word_value = '0;
        known = 1'b1;
        for (byte_lane = 0; byte_lane < 4; byte_lane++) begin
            byte_addr = longint'(addr) + byte_lane;
            if (model_byte.exists(byte_addr))
                word_value[byte_lane*8 +: 8] = model_byte[byte_addr];
            else begin
                known = 1'b0;
                word_value[byte_lane*8 +: 8] = '0;
            end
        end
        return word_value;
    endfunction

    function void write_model_word(
        input bit [31:0] addr,
        input bit [31:0] data,
        input bit [3:0] strobe
    );
        longint unsigned byte_addr;
        int byte_lane;
        for (byte_lane = 0; byte_lane < 4; byte_lane++) begin
            if (strobe[byte_lane]) begin
                byte_addr = longint'(addr) + byte_lane;
                model_byte[byte_addr] = data[byte_lane*8 +: 8];
            end
        end
        memory_model_writes++;
    endfunction

    function automatic pending_memory_read_t make_read_snapshot(
        input bit [31:0] addr,
        input bit [3:0] words,
        input bit is_line,
        input bit access_ok
    );
        pending_memory_read_t item;
        bit word_known;
        bit all_known;
        bit [31:0] word_value;
        int lane;
        item = '0;
        item.addr = addr;
        item.check_words = words;
        item.check_data = access_ok;
        item.is_line = is_line;
        all_known = 1'b1;
        for (lane = 0; lane < 4; lane++) begin
            if (words[lane]) begin
                word_value = read_model_word(addr + (lane * 4), word_known);
                item.expected[lane*32 +: 32] = word_value;
                all_known &= word_known;
            end
        end
        if (access_ok && !all_known) begin
            item.check_data = 1'b0;
            memory_unknown_reads++;
            `uvm_error("CLUSTER_MEMORY_UNKNOWN", $sformatf(
                "accepted read has uninitialized reference bytes addr=0x%08h words=%b",
                addr, words))
        end
        return item;
    endfunction

    function automatic pending_memory_read_t annotate_snapshot(
        input pending_memory_read_t source,
        input int client,
        input bit [6:0] engines,
        input int lane_id
    );
        pending_memory_read_t item;
        int word_lane;
        int bank_id;
        item = source;
        item.client = client[2:0];
        item.engines = engines;
        item.epoch = memory_epoch[15:0];
        for (word_lane = 0; word_lane < 4; word_lane++) begin
            if (item.check_words[word_lane]) begin
                bank_id = ((item.addr >> 2) + word_lane) & 3;
                item.banks[bank_id] = 1'b1;
            end
        end
        if (client == 5 && lane_id >= 0 &&
            item.banks != (4'b0001 << lane_id))
            `uvm_error("CLUSTER_MEMORY_BANK", $sformatf(
                "CNM lane=%0d accepted address=0x%08h maps to bank mask=%b",
                lane_id, item.addr, item.banks))
        for (bank_id = 0; bank_id < 4; bank_id++)
            if (item.banks[bank_id]) read_bank_hits[bank_id]++;
        for (bank_id = 0; bank_id < 7; bank_id++)
            if (engines[bank_id]) read_engine_hits[bank_id]++;
        return item;
    endfunction

    function void compare_snapshot(
        input pending_memory_read_t item,
        input bit [127:0] actual,
        input int client,
        input int lane_id
    );
        int lane;
        if (!item.check_data) return;
        for (lane = 0; lane < 4; lane++) begin
            if (item.check_words[lane]) begin
                memory_data_checks++;
                if (actual[lane*32 +: 32] !== item.expected[lane*32 +: 32]) begin
                    memory_data_mismatches++;
                    note_mutation_caught("memory_data");
                    `uvm_error("CLUSTER_MEMORY_MISMATCH", $sformatf(
                        "client=%0d lane=%0d word_lane=%0d addr=0x%08h expected=0x%08h actual=0x%08h",
                        client, lane_id, lane, item.addr + (lane * 4),
                        item.expected[lane*32 +: 32], actual[lane*32 +: 32]))
                end
            end
        end
    endfunction

    function void write_compute_cluster(ai_compute_cluster_obs obs);
        int client;
        int lane;
        bit [6:0] invalid_done_mask;
        bit [6:0] missing_done_mask;
        bit [6:0] accepted_engine_mask;
        pending_memory_read_t item;
        bit [127:0] actual;
        observations++;
        if (obs.reset_active) begin
            if (!reset_active_previous) memory_epoch++;
            if (!reset_active_previous) task_epoch++;
            reset_active_previous = 1'b1;
            active_engine_seen = 7'd0;
            cnm_reject_pending = 0;
            task_resets_abandoned += task_queue.size();
            if (completion_record_active && completion_word_index < 4)
                task_partial_completions_reset++;
            if (completion_tail_check_pending)
                task_tail_checks_reset++;
            task_queue.delete();
            expected_by_seq.delete();
            write_ledger.on_reset(task_epoch);
            for (int e = 0; e < 7; e++) engine_owner_seq[e] = 0;
            completion_record_active = 1'b0;
            completion_tail_check_pending = 1'b0;
            for (client = 0; client < 6; client++) begin
                if (pending_reads[client] != 0)
                    reset_dropped_reads += pending_reads[client];
                pending_reads[client] = 0;
                pending_memory_reads[client].delete();
            end
            for (lane = 0; lane < 4; lane++) begin
                cnm_pending_lane_reads[lane] = 0;
                pending_cnm_lane_reads[lane].delete();
            end
            return;
        end
        reset_active_previous = 1'b0;

        capture_task_descriptor(obs);
        commit_completed_engines(obs);
        match_task_launch(obs);
        start_task_completion(obs);
        accept_task_completion_word(obs);
        finish_task_completion(obs);
        retire_no_completion_task(obs);
        check_task_tail_commit(obs);

        invalid_done_mask = obs.engine_done & ~(active_engine_seen | obs.engine_busy);
        // The disabled CNM stub rejects a launch without asserting busy.
        // Require an observed request and an error response for this path.
        if (!cnm_enabled) begin
            if (obs.launch_valid && obs.launch_op inside {8'h20, 8'h21})
                cnm_reject_pending = 1;
            if (obs.engine_done[2] && cnm_reject_pending && obs.engine_error[2]) begin
                invalid_done_mask[2] = 0;
                cnm_reject_pending = 0;
            end
        end
        if (invalid_done_mask != 0) begin
            invalid_engine_done++;
            note_mutation_caught("engine_done_lifecycle");
            `uvm_error("CLUSTER_DONE_WITHOUT_ACTIVE", $sformatf(
                "engine_done=%07b has no active transaction; busy=%07b previously_active=%07b",
                obs.engine_done, obs.engine_busy, active_engine_seen))
        end
        missing_done_mask = active_engine_seen & ~obs.engine_busy &
                            ~obs.engine_done & ~obs.engine_error;
        if (missing_done_mask != 0) begin
            note_mutation_caught("engine_done_lifecycle");
            `uvm_error("CLUSTER_MISSING_DONE", $sformatf(
                "active engines stopped without done/error: engines=%07b",
                missing_done_mask))
            // Retire the bad observation after reporting it so one missing
            // pulse does not cascade into an error on every later sample.
            active_engine_seen &= ~missing_done_mask;
        end
        active_engine_seen |= obs.engine_busy;
        active_engine_seen &= ~(obs.engine_done | (obs.engine_error & ~obs.engine_busy));
        if (obs.multi_engine_abort) active_engine_seen = 7'd0;

        if (obs.core_busy !== (|obs.engine_busy))
            `uvm_error("CLUSTER_BUSY", $sformatf("core_busy=%b engine_busy=%07b", obs.core_busy, obs.engine_busy))
        if (|obs.engine_busy) busy_observations++;
        if ($countones(obs.engine_busy) > 1) overlap_observations++;
        if (|obs.engine_done) engine_done_events++;
        if (|obs.engine_error) engine_error_events++;

        // Return-side checking precedes request snapshot insertion. This
        // mirrors the registered SRAM response and supports back-to-back reads.
        if (obs.rsp_valid) begin
            spad_responses++;
            if (obs.rsp_client > 3'd5) begin
                orphan_responses++;
                `uvm_error("CLUSTER_RSP_CLIENT", $sformatf("response has illegal arbiter client=%0d", obs.rsp_client))
            end else if (pending_reads[obs.rsp_client] == 0) begin
                orphan_responses++;
                note_mutation_caught("response_owner_route");
                `uvm_error("CLUSTER_ORPHAN_RSP", $sformatf("response for client=%0d has no accepted read", obs.rsp_client))
            end else begin
                pending_reads[obs.rsp_client]--;
                if (obs.rsp_client == 3'd3) begin
                    matrix_tag_responses++;
                    if (!obs.matrix_rsp_valid || (|obs.cnm_rsp_valid))
                        `uvm_error("CLUSTER_MATRIX_RSP_ROUTE", $sformatf("Matrix tag routed incorrectly: matrix_valid=%b cnm_valid=%b", obs.matrix_rsp_valid, obs.cnm_rsp_valid))
                    if (pending_memory_reads[3].size() == 0)
                        `uvm_error("CLUSTER_MEMORY_ORPHAN", "banked response has no memory snapshot")
                    else begin
                        item = pending_memory_reads[3].pop_front();
                        if (item.epoch != memory_epoch[15:0]) begin
                            stale_epoch_responses++;
                            `uvm_error("CLUSTER_MEMORY_EPOCH", $sformatf(
                                "client=%0d accepted_epoch=%0d current_epoch=%0d addr=0x%08h",
                                item.client, item.epoch, memory_epoch, item.addr))
                        end
                        actual = {obs.banked_rdata[3], obs.banked_rdata[2],
                                  obs.banked_rdata[1], obs.banked_rdata[0]};
                        compare_snapshot(item, actual, 3, -1);
                    end
                end else if (obs.rsp_client == 3'd5) begin
                    cnm_tag_responses++;
                    if (!(|obs.cnm_rsp_valid) || obs.matrix_rsp_valid) begin
                        note_mutation_caught("response_owner_route");
                        `uvm_error("CLUSTER_CNM_RSP_ROUTE", $sformatf("CNM tag routed incorrectly: matrix_valid=%b cnm_valid=%b", obs.matrix_rsp_valid, obs.cnm_rsp_valid))
                    end
                end else begin
                    if (pending_memory_reads[obs.rsp_client].size() == 0)
                        `uvm_error("CLUSTER_MEMORY_ORPHAN", $sformatf("client=%0d response has no memory snapshot", obs.rsp_client))
                    else begin
                        item = pending_memory_reads[obs.rsp_client].pop_front();
                        if (item.epoch != memory_epoch[15:0]) begin
                            stale_epoch_responses++;
                            `uvm_error("CLUSTER_MEMORY_EPOCH", $sformatf(
                                "client=%0d accepted_epoch=%0d current_epoch=%0d addr=0x%08h",
                                item.client, item.epoch, memory_epoch, item.addr))
                        end
                        actual = item.is_line ? obs.selected_line_rdata : {96'd0, obs.selected_rsp_rdata};
                        compare_snapshot(item, actual, obs.rsp_client, -1);
                    end
                end
            end
        end else if ((|obs.cnm_rsp_valid) || obs.matrix_rsp_valid) begin
            `uvm_error("CLUSTER_UNTAGGED_RSP", $sformatf("engine response route asserted without arbiter response: matrix=%b cnm=%b", obs.matrix_rsp_valid, obs.cnm_rsp_valid))
        end

        for (lane = 0; lane < 4; lane++) begin
            if (obs.cnm_rsp_valid[lane]) begin
                if (obs.rsp_client != 3'd5)
                    `uvm_error("CLUSTER_CNM_LANE_TAG", $sformatf("CNM lane %0d response has arbiter tag %0d", lane, obs.rsp_client))
                if (cnm_pending_lane_reads[lane] == 0)
                    `uvm_error("CLUSTER_CNM_ORPHAN_LANE", $sformatf("CNM lane %0d response has no accepted lane read", lane))
                else begin
                    cnm_pending_lane_reads[lane]--;
                    cnm_lane_responses[lane]++;
                    if (pending_cnm_lane_reads[lane].size() == 0)
                        `uvm_error("CLUSTER_MEMORY_ORPHAN", $sformatf("CNM lane=%0d response has no memory snapshot", lane))
                    else begin
                        item = pending_cnm_lane_reads[lane].pop_front();
                        if (item.epoch != memory_epoch[15:0]) begin
                            stale_epoch_responses++;
                            `uvm_error("CLUSTER_MEMORY_EPOCH", $sformatf(
                                "CNM lane=%0d accepted_epoch=%0d current_epoch=%0d addr=0x%08h",
                                lane, item.epoch, memory_epoch, item.addr))
                        end
                        actual = {96'd0, obs.cnm_rdata[lane]};
                        compare_snapshot(item, actual, 5, lane);
                    end
                end
            end
        end

        // Host writes initialize/update BOTH Observed Memory and Expected Memory.
        if (obs.host_valid && obs.host_write && obs.host_access_ok) begin
            write_model_word(obs.host_addr, obs.host_wdata, obs.host_wstrb);
            write_expected_word(obs.host_addr, obs.host_wdata, obs.host_wstrb);
        end

        // All scalar scheduler clients share the arbiter's selected 32-bit
        // request bus. Their ready lines differ but the address/data owner is
        // captured by the arbiter tag in the same cycle.
        if (obs.selected_spad_valid && obs.selected_spad_ready &&
            obs.selected_spad_write && obs.selected_spad_access_ok) begin
            write_model_word(obs.selected_spad_addr, obs.selected_spad_wdata, 4'hf);
            // DMA writes (client 4) also update Expected Memory; compute writes do NOT.
            if (obs.request_client == 3'd4)
                write_expected_word(obs.selected_spad_addr, obs.selected_spad_wdata, 4'hf);
            if (obs.request_client == 3'd2) begin
                int unsigned owner_seq = 0;
                accepted_engine_mask = obs.engine_req_valid & obs.engine_req_ready;
                if ($countones(accepted_engine_mask) != 1)
                    `uvm_error("CLUSTER_MEMORY_OWNER", $sformatf(
                        "accepted core write must have one engine owner: valid=%07b ready=%07b addr=0x%08h",
                        obs.engine_req_valid, obs.engine_req_ready, obs.selected_spad_addr))
                for (lane = 0; lane < 7; lane++) begin
                    if (accepted_engine_mask[lane]) begin
                        write_engine_hits[lane]++;
                        owner_seq = engine_owner_seq[lane];
                    end
                end
                write_ledger.record_write(task_epoch, owner_seq, obs.request_client,
                                          obs.selected_spad_addr, obs.selected_spad_wdata, 4'hf);
            end
        end
        if (obs.selected_line_valid && obs.selected_line_ready &&
            obs.selected_line_write && obs.selected_line_access_ok) begin
            if (obs.selected_line_wstrb == 16'hffff)
                full_line_write_masks++;
            else if (obs.selected_line_wstrb == 16'h0000)
                zero_line_write_masks++;
            else
                partial_line_write_masks++;
            if ((obs.request_client == 3'd2) && obs.engine_busy[3] &&
                (obs.selected_line_wstrb != 16'hffff)) begin
                note_mutation_caught("matrix_write_mask");
                `uvm_error("CLUSTER_MATRIX_WSTRB", $sformatf(
                    "Matrix line write mask expected=ffff actual=%04h addr=0x%08h",
                    obs.selected_line_wstrb, obs.selected_line_addr))
            end
            if ((obs.request_client == 3'd2) && obs.engine_busy[3])
                write_engine_hits[3]++;
            for (lane = 0; lane < 4; lane++) begin
                write_model_word(obs.selected_line_addr + (lane * 4),
                                 obs.selected_line_wdata[lane*32 +: 32],
                                 obs.selected_line_wstrb[lane*4 +: 4]);
                if (obs.request_client == 3'd2)
                    write_ledger.record_write(task_epoch, engine_owner_seq[3], obs.request_client,
                                              obs.selected_line_addr + (lane * 4),
                                              obs.selected_line_wdata[lane*32 +: 32],
                                              obs.selected_line_wstrb[lane*4 +: 4]);
                if (obs.request_client == 3'd4)
                    write_expected_word(obs.selected_line_addr + (lane * 4),
                                        obs.selected_line_wdata[lane*32 +: 32],
                                        obs.selected_line_wstrb[lane*4 +: 4]);
            end
        end

        if (obs.selected_banked_valid && obs.selected_banked_ready &&
            (obs.request_client == 3'd3) &&
            (obs.selected_banked_addr !== obs.matrix_banked_req_addr)) begin
            note_mutation_caught("matrix_request_address");
            `uvm_error("CLUSTER_MATRIX_ADDR", $sformatf(
                "Matrix banked request address mismatch: source=0x%08h selected=0x%08h",
                obs.matrix_banked_req_addr, obs.selected_banked_addr))
        end

        // Requests are snapshotted only after a real arbiter admission. This
        // scoreboard covers descriptor/completion/core/DMA scalar reads,
        // Matrix/DMA lines, all four Matrix bank lanes, and independent CNM lanes.
        for (client = 0; client < 6; client++) begin
            if (obs.read_accept_mask[client]) begin
                pending_reads[client]++;
                accepted_reads++;
                case (client)
                    0, 1: pending_memory_reads[client].push_back(
                        annotate_snapshot(make_read_snapshot(obs.selected_spad_addr,
                            4'b0001, 1'b0, obs.selected_spad_access_ok),
                            client, 7'd0, -1));
                    2, 4: begin
                        accepted_engine_mask = (client == 2) ?
                            (obs.engine_req_valid & obs.engine_req_ready) : 7'd0;
                        if ((client == 2) &&
                            ($countones(accepted_engine_mask) != 1))
                            `uvm_error("CLUSTER_MEMORY_OWNER", $sformatf(
                                "accepted core read must have one engine owner: valid=%07b ready=%07b addr=0x%08h",
                                obs.engine_req_valid, obs.engine_req_ready,
                                obs.selected_spad_addr))
                        if (obs.selected_line_valid && obs.selected_line_ready &&
                            !obs.selected_line_write)
                            pending_memory_reads[client].push_back(
                                annotate_snapshot(make_read_snapshot(obs.selected_line_addr,
                                    4'b1111, 1'b1, obs.selected_line_access_ok),
                                    client, accepted_engine_mask, -1));
                        else
                            pending_memory_reads[client].push_back(
                                annotate_snapshot(make_read_snapshot(obs.selected_spad_addr,
                                    4'b0001, 1'b0, obs.selected_spad_access_ok),
                                    client, accepted_engine_mask, -1));
                    end
                    3: pending_memory_reads[client].push_back(
                        annotate_snapshot(make_read_snapshot(obs.selected_banked_addr,
                            4'b1111, 1'b0, obs.selected_banked_access_ok),
                            client, 7'b0001000, -1));
                    default: ;
                endcase
            end
        end
        for (lane = 0; lane < 4; lane++) begin
            if (obs.cnm_accept_mask[lane]) begin
                cnm_pending_lane_reads[lane]++;
                cnm_lane_accepts[lane]++;
                pending_cnm_lane_reads[lane].push_back(
                    annotate_snapshot(make_read_snapshot(obs.selected_cnm_addr[lane],
                        4'b0001, 1'b0, obs.selected_cnm_access_ok[lane]),
                        5, 7'b0000100, lane));
            end
        end
    endfunction

    function void report_phase(uvm_phase phase);
        int client;
        int lane;
        super.report_phase(phase);
        for (client = 0; client < 6; client++) begin
            if (pending_reads[client] != 0)
                `uvm_error("CLUSTER_RSP_DRAIN", $sformatf("client=%0d has %0d accepted reads without responses at test end", client, pending_reads[client]))
            if (pending_memory_reads[client].size() != 0)
                `uvm_error("CLUSTER_MEMORY_DRAIN", $sformatf("client=%0d has %0d memory snapshots at test end", client, pending_memory_reads[client].size()))
        end
        for (lane = 0; lane < 4; lane++) begin
            if (cnm_pending_lane_reads[lane] != 0)
                `uvm_error("CLUSTER_CNM_LANE_DRAIN", $sformatf("CNM lane=%0d has %0d accepted reads without response", lane, cnm_pending_lane_reads[lane]))
            if (pending_cnm_lane_reads[lane].size() != 0)
                `uvm_error("CLUSTER_MEMORY_DRAIN", $sformatf("CNM lane=%0d has %0d memory snapshots at test end", lane, pending_cnm_lane_reads[lane].size()))
        end
        if (completion_record_active)
            `uvm_error("TASK_COMPLETION_DRAIN", $sformatf(
                "task issue_sequence=%0d ended with %0d/4 completion words accepted",
                active_completion_issue_sequence, completion_word_index))
        if (completion_tail_check_pending)
            `uvm_error("TASK_COMPLETION_TAIL_DRAIN", $sformatf(
                "CPLQ_TAIL commit check pending expected=%0d", completion_expected_tail))
        if (task_queue.size() != 0)
            `uvm_error("TASK_LIFECYCLE_DRAIN", $sformatf(
                "epoch=%0d has %0d fetched tasks without committed completion",
                task_epoch, task_queue.size()))
        if (task_descriptors_seen != task_completions_retired + task_no_cpl_retired + task_resets_abandoned)
            `uvm_error("TASK_LIFECYCLE_COUNT", $sformatf(
                "descriptors=%0d retired=%0d no_cpl_retired=%0d reset_abandoned=%0d",
                task_descriptors_seen, task_completions_retired, task_no_cpl_retired, task_resets_abandoned))
        if (require_memory_traffic && memory_data_checks == 0)
            `uvm_error("CLUSTER_MEMORY_EMPTY", "memory scoreboard did not compare any returned words")
        if (memory_data_mismatches != 0 || memory_unknown_reads != 0)
            `uvm_error("CLUSTER_MEMORY_SUMMARY", $sformatf("mismatches=%0d unknown_reads=%0d", memory_data_mismatches, memory_unknown_reads))
        `uvm_info("CLUSTER_MEMORY_SCOREBOARD", $sformatf(
            "writes=%0d checked_words=%0d mismatches=%0d unknown_reads=%0d epoch=%0d stale_epoch=%0d line_wstrb={full:%0d,partial:%0d,zero:%0d} bank_hits={%0d,%0d,%0d,%0d} engine_read_hits={%0d,%0d,%0d,%0d,%0d,%0d,%0d} engine_write_hits={%0d,%0d,%0d,%0d,%0d,%0d,%0d}",
            memory_model_writes, memory_data_checks,
            memory_data_mismatches, memory_unknown_reads, memory_epoch,
            stale_epoch_responses, full_line_write_masks,
            partial_line_write_masks, zero_line_write_masks,
            read_bank_hits[0], read_bank_hits[1], read_bank_hits[2], read_bank_hits[3],
            read_engine_hits[0], read_engine_hits[1], read_engine_hits[2],
            read_engine_hits[3], read_engine_hits[4], read_engine_hits[5], read_engine_hits[6],
            write_engine_hits[0], write_engine_hits[1], write_engine_hits[2],
            write_engine_hits[3], write_engine_hits[4], write_engine_hits[5],
            write_engine_hits[6]), UVM_LOW)
        `uvm_info("CLUSTER_SCOREBOARD", $sformatf(
            "observations=%0d busy=%0d overlap=%0d done=%0d errors=%0d reads=%0d responses=%0d orphan=%0d reset_dropped=%0d matrix_rsp=%0d cnm_rsp=%0d cnm_lane_accepts={%0d,%0d,%0d,%0d} cnm_lane_responses={%0d,%0d,%0d,%0d} pending={%0d,%0d,%0d,%0d,%0d,%0d}",
            observations, busy_observations, overlap_observations,
            engine_done_events, engine_error_events, accepted_reads,
            spad_responses, orphan_responses, reset_dropped_reads,
            matrix_tag_responses, cnm_tag_responses,
            cnm_lane_accepts[0], cnm_lane_accepts[1], cnm_lane_accepts[2], cnm_lane_accepts[3],
            cnm_lane_responses[0], cnm_lane_responses[1], cnm_lane_responses[2], cnm_lane_responses[3],
            pending_reads[0], pending_reads[1], pending_reads[2],
            pending_reads[3], pending_reads[4], pending_reads[5]), UVM_LOW)
        `uvm_info("CLUSTER_TASK_LIFECYCLE", $sformatf(
            "epoch=%0d descriptors=%0d launches=%0d id_matched=%0d golden_checks=%0d tensor_words=%0d golden_skips=%0d macro_children=%0d completion_starts=%0d retired=%0d no_cpl_retired=%0d words=%0d reset_abandoned=%0d partial_reset=%0d tail_checks=%0d tail_checks_reset=%0d duplicate_descriptors=%0d unmatched_completions=%0d",
            task_epoch, task_descriptors_seen, task_launches_seen,
            task_identity_launches_matched, golden_result_checks,
            golden_tensor_word_checks, golden_skips, macro_children_verified,
            task_completions_started, task_completions_retired,
            task_no_cpl_retired,
            task_completion_word_writes, task_resets_abandoned,
            task_partial_completions_reset, task_tail_commit_checks,
            task_tail_checks_reset, task_duplicate_descriptors,
            task_unmatched_completions), UVM_LOW)
    endfunction
endclass
