// P0-1: Independent Descriptor Predictor (upgraded: supports BOTH external DDR AXI4 fetch
// AND SPAD-resident descriptor fetch, full all-field launch comparison including src1/m/n/aux0/strides,
// and automatic illegal-descriptor registration into ai_fault_oracle).
class ai_expected_launch extends uvm_object;
    bit          valid;
    bit          legal;
    bit [3:0]    expected_error_code;
    string       illegal_reason;

    bit [15:0]   task_id;
    bit [7:0]    opcode;
    bit [7:0]    flags;
    bit [31:0]   src0;
    bit [31:0]   src1;
    bit [31:0]   bias_base;
    bit [31:0]   dst;
    bit [15:0]   m_size;
    bit [15:0]   n_size;
    bit [15:0]   k_or_len;
    bit          bias_enable;
    bit [4:0]    shift;
    bit [1:0]    activation;
    bit [31:0]   aux0;
    bit [31:0]   src0_stride;
    bit [31:0]   src1_stride;
    bit [31:0]   dst_stride;
    bit [15:0]   batch_count;
    bit [15:0]   head_count;
    bit [15:0]   wait_mask;
    bit [15:0]   signal_mask;
    bit [15:0]   clear_mask;
    bit [7:0]    version;
    bit          is_macro;

    `uvm_object_utils(ai_expected_launch)
    function new(string name = "ai_expected_launch");
        super.new(name);
    endfunction
endclass

`uvm_analysis_imp_decl(_dpred_axi4)
`uvm_analysis_imp_decl(_dpred_compute)

class ai_descriptor_predictor extends uvm_component;
    `uvm_component_utils(ai_descriptor_predictor)

    uvm_analysis_imp_dpred_axi4    #(ai_axi4_observed_item, ai_descriptor_predictor)  axi4_imp;
    uvm_analysis_imp_dpred_compute #(ai_compute_cluster_obs, ai_descriptor_predictor) compute_imp;
    ai_fault_oracle fault_oracle;

    // External DDR descriptor fetch buffer (AXI4 rid==0: 4 beats x 128-bit = 16 words)
    bit [31:0]   ddr_raw_words[0:15];
    int unsigned ddr_beat_idx;
    bit          ddr_beat_err;

    // SPAD-resident descriptor fetch buffer (SPAD client 0: 16 x 32-bit responses)
    bit [31:0]   spad_raw_words[0:15];
    int unsigned spad_word_idx;
    bit          spad_word_err;

    bit          reset_prev;

    ai_expected_launch pending_q[$];
    int unsigned ddr_descriptors_decoded;
    int unsigned spad_descriptors_decoded;
    int unsigned legal_descriptors;
    int unsigned illegal_descriptors;
    int unsigned macro_parents_decoded;
    int unsigned launch_allfield_checks;
    int unsigned launch_field_mismatches;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        axi4_imp    = new("axi4_imp", this);
        compute_imp = new("compute_imp", this);
    endfunction

    function automatic bit is_known_opcode(bit [7:0] op);
        return (op inside {
            8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15, 8'h16, 8'h17,
            8'h20, 8'h21,
            8'h30, 8'h31, 8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37, 8'h38, 8'h39,
            `ifdef AI_ENABLE_SFU_GELU_RQ
            8'h3c,
`endif
            8'h40, 8'h41, 8'h42, 8'h43, 8'h44,
            8'h50, 8'h51, 8'h52, 8'h53,
            8'h60
        });
    endfunction

    function automatic ai_expected_launch decode_raw_64b(input bit [31:0] w[0:15]);
        ai_expected_launch exp;
        exp = ai_expected_launch::type_id::create("exp_launch");
        exp.valid       = 1'b1;
        exp.opcode      = w[0][7:0];
        exp.flags       = w[7][7:0];
        exp.task_id     = w[0][31:16];
        exp.src0        = w[1];
        exp.src1        = w[2];
        exp.bias_base   = w[3];
        exp.dst         = w[4];
        exp.m_size      = w[5][15:0];
        exp.n_size      = w[5][31:16];
        exp.k_or_len    = w[6][15:0];
        exp.bias_enable = w[7][0];
        exp.aux0        = w[8];
        exp.shift       = w[9][4:0];
        exp.activation  = w[9][6:5];
        exp.src0_stride = w[10];
        exp.src1_stride = w[11];
        exp.dst_stride  = w[12];
        exp.batch_count = w[13][15:0];
        exp.head_count  = w[13][31:16];
        exp.wait_mask   = w[14][15:0];
        exp.signal_mask = w[14][31:16];
        exp.version     = w[15][7:0];
        exp.clear_mask  = w[15][31:16];
        exp.is_macro    = (exp.opcode inside {8'h40, 8'h41, 8'h42});

        // Independent ABI v7.4 legality validation
        exp.legal               = 1'b1;
        exp.expected_error_code = 4'd0;
        if (!is_known_opcode(exp.opcode)) begin
            exp.legal               = 1'b0;
            exp.expected_error_code = 4'd2; // ERR_OP
            exp.illegal_reason      = $sformatf("ILLEGAL_OPCODE_0x%02h", exp.opcode);
        end else if (exp.version > 8'd7) begin
            exp.legal               = 1'b0;
            exp.expected_error_code = 4'd7; // ERR_DESC
            exp.illegal_reason      = $sformatf("UNSUPPORTED_VERSION_%0d", exp.version);
        end else if ((exp.src0[1:0] != 2'b00) || (exp.dst[1:0] != 2'b00)) begin
            exp.legal               = 1'b0;
            exp.expected_error_code = 4'd7; // ERR_DESC alignment
            exp.illegal_reason      = "UNALIGNED_SRC0_OR_DST";
        end else if (exp.k_or_len == 16'd0 && !exp.is_macro && !(exp.opcode inside {8'h16, 8'h17})) begin
            exp.legal               = 1'b0;
            exp.expected_error_code = 4'd7; // ERR_DESC zero length
            exp.illegal_reason      = "ZERO_K_OR_LEN";
        end
        if (exp.legal && exp.opcode == 8'h3c &&
            (exp.version != 7 || exp.flags != 8'h90 || exp.src1 != 0 ||
             exp.bias_base != 0 || exp.m_size != 1 || exp.n_size != 1 ||
             exp.k_or_len < 4 || exp.k_or_len > 1024 || exp.k_or_len % 4 != 0 ||
             exp.activation != 0 || exp.aux0 != 0 || exp.src0_stride != 0 ||
             exp.src1_stride != 0 || exp.dst_stride != 0 || exp.batch_count != 0 ||
             exp.head_count != 0 ||
             longint'(exp.src0)+4*longint'(exp.k_or_len)>524288 ||
             longint'(exp.dst)+longint'(exp.k_or_len)>524288 ||
             !(longint'(exp.src0)+4*longint'(exp.k_or_len)<=longint'(exp.dst) ||
               longint'(exp.dst)+longint'(exp.k_or_len)<=longint'(exp.src0)))) begin
            exp.legal=0;
            exp.expected_error_code=7;
            exp.illegal_reason="FUSION_FIELDS";
        end
        return exp;
    endfunction

    protected function void enqueue_decoded(ai_expected_launch exp);
        if (exp.legal) begin
            legal_descriptors++;
            if (exp.is_macro)
                macro_parents_decoded++;
            else
                pending_q.push_back(exp);
        end else begin
            illegal_descriptors++;
            if (fault_oracle != null) begin
                fault_oracle.expect_fault(
                    exp.task_id,
                    (exp.expected_error_code == 4'd2) ? FORACLE_FAULT_ILLEGAL_OP : FORACLE_FAULT_PROT_VIOLATION,
                    FORACLE_PHASE_DECODE,
                    exp.expected_error_code);
            end
        end
    endfunction

    function void write_dpred_axi4(ai_axi4_observed_item tr);
        ai_expected_launch exp;
        if (tr == null) return;
        // External DDR descriptor fetch uses AXI ID 0, 4 beats of 128 bits (64B)
        if (tr.kind == AXI_R && tr.id == 4'd0) begin
            if (tr.resp != 2'b00) ddr_beat_err = 1'b1;
            if (ddr_beat_idx < 4) begin
                ddr_raw_words[ddr_beat_idx*4 + 0] = tr.data[31:0];
                ddr_raw_words[ddr_beat_idx*4 + 1] = tr.data[63:32];
                ddr_raw_words[ddr_beat_idx*4 + 2] = tr.data[95:64];
                ddr_raw_words[ddr_beat_idx*4 + 3] = tr.data[127:96];
            end
            ddr_beat_idx++;
            if (tr.last) begin
                if (!ddr_beat_err && ddr_beat_idx == 4) begin
                    exp = decode_raw_64b(ddr_raw_words);
                    ddr_descriptors_decoded++;
                    enqueue_decoded(exp);
                end
                ddr_beat_idx = 0;
                ddr_beat_err = 1'b0;
            end
        end
    endfunction

    function void write_dpred_compute(ai_compute_cluster_obs obs);
        ai_expected_launch exp;
        if (obs == null) return;
        if (obs.reset_active) begin
            if (!reset_prev) begin
                ddr_beat_idx  = 0;
                ddr_beat_err  = 1'b0;
                spad_word_idx = 0;
                spad_word_err = 1'b0;
                pending_q.delete();
            end
            reset_prev = 1'b1;
            return;
        end
        reset_prev = 1'b0;

        // SPAD-resident descriptor fetch: client 0 returns 16 x 32-bit words
        if (obs.rsp_valid && obs.rsp_client == 3'd0) begin
            if (obs.selected_rsp_error) spad_word_err = 1'b1;
            if (spad_word_idx < 16)
                spad_raw_words[spad_word_idx] = obs.selected_rsp_rdata;
            spad_word_idx++;
            if (spad_word_idx == 16) begin
                if (!spad_word_err) begin
                    exp = decode_raw_64b(spad_raw_words);
                    spad_descriptors_decoded++;
                    enqueue_decoded(exp);
                end
                spad_word_idx = 0;
                spad_word_err = 1'b0;
            end
        end
    endfunction

    // Pop matching independent Expected Launch and run ALL-FIELD comparison vs DUT actual launch.
    function automatic ai_expected_launch match_and_verify_launch(ai_compute_cluster_obs obs);
        ai_expected_launch exp;
        bit [15:0] actual_k_or_len;
        if (obs == null || !obs.launch_valid) return null;
        foreach (pending_q[idx]) begin
            if (pending_q[idx].task_id == obs.launch_task_id &&
                pending_q[idx].opcode  == obs.launch_op) begin
                exp = pending_q[idx];
                pending_q.delete(idx);
                launch_allfield_checks++;

                actual_k_or_len = (obs.launch_op inside {8'h11, 8'h12, 8'h13, 8'h14, 8'h15, 8'h30, 8'h31, 8'h52, 8'h53}) ?
                                  obs.launch_k : obs.launch_length;

                if (exp.src0 !== obs.launch_src0 ||
                    exp.src1 !== obs.launch_src1 ||
                    exp.dst  !== obs.launch_dst  ||
                    exp.k_or_len !== actual_k_or_len ||
                    exp.m_size !== obs.launch_m ||
                    exp.n_size !== obs.launch_n ||
                    exp.shift !== obs.launch_shift ||
                    exp.activation !== obs.launch_activation ||
                    exp.bias_enable !== obs.launch_bias_enable ||
                    (exp.bias_enable && exp.bias_base !== obs.launch_bias_base) ||
                    exp.aux0 !== obs.launch_aux0 ||
                    exp.src0_stride !== obs.launch_src0_stride ||
                    exp.src1_stride !== obs.launch_src1_stride) begin
                    launch_field_mismatches++;
                    `uvm_error("DESC_PRED_LAUNCH_MISMATCH", $sformatf(
                        "Independent 64B descriptor decode != DUT launch for task_id=0x%04h op=0x%02h: src0(0x%08h/0x%08h) src1(0x%08h/0x%08h) dst(0x%08h/0x%08h) m(%0d/%0d) n(%0d/%0d) k/len(%0d/%0d) aux0(0x%08h/0x%08h)",
                        obs.launch_task_id, obs.launch_op,
                        exp.src0, obs.launch_src0,
                        exp.src1, obs.launch_src1,
                        exp.dst, obs.launch_dst,
                        exp.m_size, obs.launch_m,
                        exp.n_size, obs.launch_n,
                        exp.k_or_len, actual_k_or_len,
                        exp.aux0, obs.launch_aux0))
                end
                return exp;
            end
        end
        return null;
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if ((ddr_descriptors_decoded + spad_descriptors_decoded) > 0) begin
            `uvm_info("DESC_PREDICTOR_SUMMARY", $sformatf(
                "ddr=%0d spad=%0d legal=%0d illegal=%0d macro_parents=%0d launch_allfield_checks=%0d mismatches=%0d",
                ddr_descriptors_decoded, spad_descriptors_decoded,
                legal_descriptors, illegal_descriptors, macro_parents_decoded,
                launch_allfield_checks, launch_field_mismatches), UVM_LOW)
        end
    endfunction
endclass
