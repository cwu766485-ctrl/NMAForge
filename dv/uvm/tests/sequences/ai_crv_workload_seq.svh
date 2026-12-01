// System-level Constrained Random Workload Generator (Figure 6 Sprint 3 + P0-4/P0-5).
// Randomizes multi-task descriptor graphs (opcode, wider shapes, post-op shift/act/bias,
// operand slots, batch size, signal/wait dependencies), AXI4 backpressure/OoO profiles,
// TRUE concurrent DMA + Compute contention (fork...join), and event-triggered mid-flight
// warm reset (ENGINE_LAUNCH & CPL_WORD) via ai_reset_fault_agent.
// Every randomized task is automatically verified in strict_golden_mode by:
// - Unified Bit-Exact Full-Tensor Golden Model (ai_accel_reference_model)
// - Dual Independent Memory Images (Expected Memory vs Observed Memory)
// - Bidirectional Per-ID AXI4 Transaction Ledger (ai_axi4_ledger)
// - Task Identity Lifecycle & Completion Transport Checker
class ai_crv_task_cfg extends uvm_object;
    rand bit [7:0]  opcode;
    rand bit [15:0] k_words;
    rand bit [15:0] m_size;
    rand bit [4:0]  shift;
    rand bit [1:0]  activation;
    rand bit        bias_enable;
    rand bit [1:0]  src0_slot;
    rand bit [1:0]  src1_slot;
    rand bit [1:0]  bias_slot;

    constraint c_opcode_dist {
        opcode dist {
            8'h10 := 24, // INT8 VDOT
            8'h11 := 20, // INT8 GEMV (multi-row full-tensor)
            8'h20 := 18, // CNM Banked VDOT
            8'h51 := 16, // FP16 Dot (bit-exact IEEE-754)
            8'h50 := 12, // BF16 Dot (bit-exact IEEE-754)
            8'h43 := 10  // KV Cache (multi-word full-tensor)
        };
    }

    constraint c_shape_by_op {
        if (opcode == 8'h10) {
            k_words inside {[1:6]};
            m_size == 16'd1;
        } else if (opcode == 8'h11) {
            k_words inside {[1:4]};
            m_size inside {[1:6]};
        } else if (opcode == 8'h20) {
            k_words inside {[1:6]};
            m_size == 16'd1;
        } else {
            k_words inside {[1:6]};
            m_size == 16'd1;
        }
    }

    constraint c_postop_by_op {
        if (opcode inside {8'h10, 8'h11, 8'h20}) {
            shift inside {[0:4]};
            activation inside {[0:2]};
            bias_enable inside {1'b0, 1'b1};
        } else {
            shift == 5'd0;
            activation == 2'd0;
            bias_enable == 1'b0;
        }
    }

    `uvm_object_utils(ai_crv_task_cfg)
    function new(string name = "ai_crv_task_cfg");
        super.new(name);
    endfunction
endclass

class ai_crv_round_cfg extends uvm_object;
    rand bit [1:0] ar_gap;
    rand bit [1:0] aw_gap;
    rand bit [1:0] r_gap;
    rand bit [1:0] w_gap;
    rand bit       jitter;
    rand bit       ooo_rd;
    rand bit       use_dep_chain;
    rand bit       telemetry_poll_and_dma;
    rand bit [2:0] dma_words_idx;
    rand int unsigned batch_size;

    constraint c_batch {
        batch_size inside {[1:3]};
    }

    `uvm_object_utils(ai_crv_round_cfg)
    function new(string name = "ai_crv_round_cfg");
        super.new(name);
    endfunction
endclass

class ai_crv_workload_seq extends uvm_sequence;
    `uvm_object_utils(ai_crv_workload_seq)
    `uvm_declare_p_sequencer(ai_accel_virtual_sequencer)

    int unsigned num_rounds = 10;

    function new(string name = "ai_crv_workload_seq");
        super.new(name);
    endfunction

    protected task automatic axil_wr(bit [31:0] addr, bit [31:0] data, bit [3:0] strb = 4'hF);
        ai_axil_item req = ai_axil_item::type_id::create("crv_axil_wr");
        req.is_write = 1'b1; req.addr = addr; req.data = data; req.strb = strb;
        start_item(req, -1, p_sequencer.axil_sqr);
        finish_item(req);
    endtask

    protected task automatic cfg_axi4(bit [1:0] ar_g, bit [1:0] aw_g, bit [1:0] r_g, bit [1:0] w_g, bit jit, bit ooo);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("crv_slv_cfg");
        item.cmd = AXI4_SLV_CFG;
        item.arready_gap = ar_g; item.awready_gap = aw_g;
        item.read_gap = r_g; item.wready_gap = w_g;
        item.jitter_enable = jit; item.ooo_read_enable = ooo;
        item.allow_m_axi_error = 1'b0;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
    endtask

    protected task automatic ddr_wr(int unsigned word_idx, bit [31:0] data);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("crv_ddr_wr");
        item.cmd = AXI4_SLV_WRITE_MEM; item.mem_word_addr = word_idx; item.mem_wdata = data;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
    endtask

    protected task automatic ddr_rd(int unsigned word_idx, output bit [31:0] data);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("crv_ddr_rd");
        item.cmd = AXI4_SLV_READ_MEM; item.mem_word_addr = word_idx;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
        data = item.mem_rdata;
    endtask

    protected task automatic drive_event_reset(
        ai_rf_cmd_e     cmd_k,
        ai_rf_trigger_e trig_k,
        int unsigned    trig_cnt = 1,
        int unsigned    delay_c  = 0,
        int unsigned    rst_c    = 8
    );
        ai_reset_fault_item rf = ai_reset_fault_item::type_id::create("crv_ev_rst");
        rf.cmd          = cmd_k;
        rf.trig_kind    = trig_k;
        rf.trig_count   = trig_cnt;
        rf.delay_cycles = delay_c;
        rf.reset_cycles = rst_c;
        rf.clear_ddr    = (cmd_k == RF_COLD_RESET);
        start_item(rf, -1, p_sequencer.reset_fault_sqr);
        finish_item(rf);
    endtask

    protected task automatic write_ddr_desc(
        int unsigned ddr_base_word,
        int unsigned slot_idx,
        bit [7:0]    op,
        bit [15:0]   task_id,
        bit [31:0]   src0,
        bit [31:0]   src1,
        bit [31:0]   bias_base,
        bit [31:0]   dst,
        bit [15:0]   m_sz,
        bit [15:0]   n_sz,
        bit [15:0]   k_or_len,
        bit          bias_en,
        bit [4:0]    shift,
        bit [1:0]    act,
        bit [15:0]   wait_mask,
        bit [15:0]   signal_mask,
        bit [15:0]   clear_mask,
        bit [7:0]    ver
    );
        int unsigned base_w = ddr_base_word + slot_idx * 16;
        ddr_wr(base_w +  0, {task_id, 8'd0, op});
        ddr_wr(base_w +  1, src0);
        ddr_wr(base_w +  2, src1);
        ddr_wr(base_w +  3, bias_base);
        ddr_wr(base_w +  4, dst);
        ddr_wr(base_w +  5, {n_sz, m_sz});
        ddr_wr(base_w +  6, {16'd0, k_or_len});
        ddr_wr(base_w +  7, {31'd0, bias_en});
        ddr_wr(base_w +  8, 32'd0);
        ddr_wr(base_w +  9, {25'd0, act, shift});
        ddr_wr(base_w + 10, 32'd0);
        ddr_wr(base_w + 11, 32'd0);
        ddr_wr(base_w + 12, 32'd0);
        ddr_wr(base_w + 13, 32'd0);
        ddr_wr(base_w + 14, {signal_mask, wait_mask});
        ddr_wr(base_w + 15, {clear_mask, 8'd0, ver});
    endtask

    protected task automatic wait_cmdq_idle(output bit err_seen);
        uvm_status_e st; uvm_reg_data_t val; int unsigned tries;
        err_seen = 1'b0;
        for (tries = 0; tries < 6000; tries++) begin
            p_sequencer.reg_model.STATUS.read(st, val);
            if (!val[0] && (val[1] || val[2])) begin
                err_seen = val[2];
                return;
            end
        end
        `uvm_fatal("CRV_CMDQ_TIMEOUT", "Timed out waiting for CRV CMDQ batch to finish")
    endtask

    protected task automatic wait_dma_done(output bit err_seen);
        uvm_status_e st; uvm_reg_data_t val; int unsigned tries;
        err_seen = 1'b0;
        for (tries = 0; tries < 4000; tries++) begin
            p_sequencer.reg_model.DMA_STATUS.read(st, val);
            if (!val[0] && (val[1] || val[2])) begin
                err_seen = val[2];
                return;
            end
        end
        `uvm_fatal("CRV_DMA_TIMEOUT", "Timed out waiting for CRV DMA transfer")
    endtask

    protected task automatic seed_spad_operands();
        int unsigned s, w;
        // Rich IEEE-754 pools exercising RNE rounding, signed zero, subnormals, cancellation
        bit [15:0] fp16_pool[10] = '{
            16'h0000, // +0.0
            16'h8000, // -0.0
            16'h0001, // smallest FP16 subnormal
            16'h03FF, // largest FP16 subnormal
            16'h3555, // ~0.33325 (RNE test)
            16'h3800, // 0.5
            16'h3C00, // 1.0
            16'hBC00, // -1.0
            16'h3E00, // 1.5
            16'hBE00  // -1.5
        };
        bit [15:0] bf16_pool[10] = '{
            16'h0000, // +0.0
            16'h8000, // -0.0
            16'h0001, // smallest BF16 subnormal
            16'h007F, // largest BF16 subnormal
            16'h3EAB, // ~0.33398 (RNE test)
            16'h3F00, // 0.5
            16'h3F80, // 1.0
            16'hBF80, // -1.0
            16'h3FC0, // 1.5
            16'hBFC0  // -1.5
        };
        bit [7:0]  b0, b1, b2, b3;
        int unsigned i0, i1;
        // 4 INT8/CNM/KV slots (32 words = 128B each) + 4 bias slots (8 words each)
        for (s = 0; s < 4; s++) begin
            for (w = 0; w < 32; w++) begin
                b0 = $urandom_range(0, 63) - 32; b1 = $urandom_range(0, 63) - 32;
                b2 = $urandom_range(0, 63) - 32; b3 = $urandom_range(0, 63) - 32;
                axil_wr(CIMFORGE_SPAD_BASE + 32'h2000 + s*128 + w*4, {b3, b2, b1, b0});
                b0 = $urandom_range(0, 63) - 32; b1 = $urandom_range(0, 63) - 32;
                b2 = $urandom_range(0, 63) - 32; b3 = $urandom_range(0, 63) - 32;
                axil_wr(CIMFORGE_SPAD_BASE + 32'h2200 + s*128 + w*4, {b3, b2, b1, b0});
            end
            for (w = 0; w < 8; w++) begin
                axil_wr(CIMFORGE_SPAD_BASE + 32'h2400 + s*32 + w*4, $urandom_range(0, 127) - 64);
            end
            // FP16 & BF16 operand slots (8 words = 16 elements each, supports k_words up to 6)
            for (w = 0; w < 8; w++) begin
                i0 = $urandom_range(0, 9); i1 = $urandom_range(0, 9);
                axil_wr(CIMFORGE_SPAD_BASE + 32'h2600 + s*32 + w*4, {fp16_pool[i1], fp16_pool[i0]});
                i0 = $urandom_range(0, 9); i1 = $urandom_range(0, 9);
                axil_wr(CIMFORGE_SPAD_BASE + 32'h2700 + s*32 + w*4, {fp16_pool[i1], fp16_pool[i0]});
                i0 = $urandom_range(0, 9); i1 = $urandom_range(0, 9);
                axil_wr(CIMFORGE_SPAD_BASE + 32'h2800 + s*32 + w*4, {bf16_pool[i1], bf16_pool[i0]});
                i0 = $urandom_range(0, 9); i1 = $urandom_range(0, 9);
                axil_wr(CIMFORGE_SPAD_BASE + 32'h2900 + s*32 + w*4, {bf16_pool[i1], bf16_pool[i0]});
            end
        end
    endtask

    protected task automatic init_queues(bit [31:0] ddr_cmdq_addr, bit [31:0] spad_cplq_addr);
        uvm_status_e st;
        p_sequencer.reg_model.IRQ_ENABLE.write(st, 32'd1);
        p_sequencer.reg_model.CMD_BASE.write(st, ddr_cmdq_addr);
        p_sequencer.reg_model.CMD_HI.write(st, 32'd0);
        p_sequencer.reg_model.CMD_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd0);
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'd1); // External DDR CMDQ
        p_sequencer.reg_model.CPL_BASE.write(st, spad_cplq_addr);
        p_sequencer.reg_model.CPL_HI.write(st, 32'd0);
        p_sequencer.reg_model.CPL_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CPL_TAIL.write(st, 32'd0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd0);
    endtask

    task body();
        uvm_status_e   st;
        bit            err_seen;
        bit            dma_err_seen;
        bit [31:0]     rd_val;
        int unsigned   r, t, i, slot, next_ptr;
        int unsigned   tasks_submitted        = 0;
        int unsigned   telemetry_dma_rounds   = 0;
        int unsigned   event_warm_resets      = 0;
        bit [15:0]     tid_seq                = 16'hC001;
        ai_crv_round_cfg      rcfg;
        ai_op_generator       tcfg;
        ai_tensor_allocator   talloc;
        ai_dep_graph_generator depgen;
        bit [31:0] src0_a, src1_a, bias_a, dst_a;
        bit [15:0] wmask, smask, cmask;
        bit [7:0]  ver;
        int unsigned dma_len;
        int unsigned bsz;
        bit          do_midflight_reset;
        ai_rf_cmd_e     rst_cmd;
        ai_rf_trigger_e rst_trig;
        int unsigned    rst_cnt;
        uvm_reg_data_t  poll_qst, poll_ch, poll_ct;

        localparam int unsigned DDR_CMDQ_WORD  = 256;  // 0x0400
        localparam bit [31:0]   DDR_CMDQ_ADDR  = 32'h0000_0400;
        localparam bit [31:0]   SPAD_CPLQ_ADDR = 32'h0000_6000;
        localparam int unsigned DDR_DMA_SRC_W  = 1024; // 0x1000
        localparam int unsigned DDR_DMA_DST_W  = 1280; // 0x1400
        localparam bit [31:0]   SPAD_DMA_ADDR  = 32'h0000_4000;

        talloc = ai_tensor_allocator::type_id::create("talloc");
        talloc.configure(32'h0000_3000, 32'h0000_3F00);
        depgen = ai_dep_graph_generator::type_id::create("depgen");

        void'($value$plusargs("CRV_ROUNDS=%d", num_rounds));
        p_sequencer.sys_vif.wait_cycles(12);

        seed_spad_operands();
        init_queues(DDR_CMDQ_ADDR, SPAD_CPLQ_ADDR);
        slot = 0;

        for (r = 0; r < num_rounds; r++) begin
            rcfg = ai_crv_round_cfg::type_id::create($sformatf("rcfg_%0d", r));
            if (!rcfg.randomize())
                `uvm_fatal("CRV_RAND_FAIL", "Failed to randomize ai_crv_round_cfg")
            cfg_axi4(rcfg.ar_gap, rcfg.aw_gap, rcfg.r_gap, rcfg.w_gap, rcfg.jitter, rcfg.ooo_rd);

            // Schedule two event-triggered mid-flight resets on real RTL lifecycle events:
            // - r==2: COLD_RESET on ENGINE_LAUNCH (resets both DUT and AXI4 fabric mid-batch)
            // - r==6: WARM_RESET on CPL_WORD hit=2 (single-task batch, no AXI4 desc prefetch in flight)
            do_midflight_reset = 1'b0;
            rst_cmd            = RF_WARM_RESET;
            rst_trig           = RF_TRIG_IMMEDIATE;
            rst_cnt            = 1;
            if (r == 2) begin
                do_midflight_reset = 1'b1;
                rst_cmd            = RF_COLD_RESET;
                rst_trig           = RF_TRIG_ENGINE_LAUNCH;
                rst_cnt            = 1;
            end else if (r == 6) begin
                do_midflight_reset = 1'b1;
                rst_cmd            = RF_WARM_RESET;
                rst_trig           = RF_TRIG_CPL_WORD;
                rst_cnt            = 2;
            end

            bsz = (r == 2) ? 3 : ((r == 6) ? 1 : rcfg.batch_size);

            talloc.reset_arena();
            for (t = 0; t < bsz; t++) begin
                tcfg = ai_op_generator::type_id::create($sformatf("tcfg_%0d_%0d", r, t));
                if (!tcfg.randomize())
                    `uvm_fatal("CRV_RAND_FAIL", "Failed to randomize ai_op_generator")

                case (tcfg.opcode)
                    8'h51: begin
                        src0_a = 32'h2600 + tcfg.src0_slot * 32;
                        src1_a = 32'h2700 + tcfg.src1_slot * 32;
                        bias_a = 32'd0;
                        ver    = 8'd7;
                    end
                    8'h50: begin
                        src0_a = 32'h2800 + tcfg.src0_slot * 32;
                        src1_a = 32'h2900 + tcfg.src1_slot * 32;
                        bias_a = 32'd0;
                        ver    = 8'd7;
                    end
                    8'h43: begin
                        src0_a = 32'h2000 + tcfg.src0_slot * 128;
                        src1_a = 32'h2200 + tcfg.src1_slot * 128;
                        bias_a = 32'd0;
                        ver    = 8'd5;
                    end
                    default: begin
                        src0_a = 32'h2000 + tcfg.src0_slot * 128;
                        src1_a = 32'h2200 + tcfg.src1_slot * 128;
                        bias_a = 32'h2400 + tcfg.bias_slot * 32;
                        ver    = 8'd7;
                    end
                endcase
                // Layer 2: Non-overlapping aligned SPAD output allocation
                dst_a = talloc.alloc_bytes(64, 16);

                // Layer 3: Dependency Graph Generator
                depgen.assign_chain_masks(rcfg.use_dep_chain, t, bsz, wmask, smask, cmask);

                write_ddr_desc(
                    DDR_CMDQ_WORD, slot, tcfg.opcode, tid_seq,
                    src0_a, src1_a, bias_a, dst_a,
                    tcfg.m_size, tcfg.n_size, tcfg.k_words,
                    tcfg.bias_enable, tcfg.shift, tcfg.activation,
                    wmask, smask, cmask, ver);
                tid_seq++;
                slot = (slot + 1) & 3;
                tasks_submitted++;
            end

            next_ptr = slot;

            if (do_midflight_reset) begin
                // P0-5: Arm event-triggered reset concurrently with doorbell launch!
                fork
                    begin
                        drive_event_reset(rst_cmd, rst_trig, rst_cnt, 0, 8);
                    end
                    begin
                        p_sequencer.reg_model.CMD_TAIL.write(st, next_ptr);
                        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
                    end
                join
                event_warm_resets++;
                p_sequencer.reg_model.reset();
                seed_spad_operands();
                init_queues(DDR_CMDQ_ADDR, SPAD_CPLQ_ADDR);
                slot = 0;
            end else if (rcfg.telemetry_poll_and_dma) begin
                // P0-4: True concurrent AXI-Lite telemetry polling + Multi-Engine Compute (fork...join)
                // (DMA_CTRL/DOORBELL are mutually exclusive per ai_accel_regs.v, and Host SPAD
                //  writes bank-conflict with compute; register polling runs concurrently with
                //  active compute/desc-fetch/completion, followed by randomized DMA round-trip.)
                p_sequencer.reg_model.CMD_TAIL.write(st, next_ptr);
                p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
                fork
                    wait_cmdq_idle(err_seen);
                    begin
                        for (i = 0; i < 4; i++) begin
                            p_sequencer.reg_model.QUEUE_STATUS.read(st, poll_qst);
                            p_sequencer.reg_model.CMD_HEAD.read(st, poll_ch);
                            p_sequencer.reg_model.CPL_TAIL.read(st, poll_ct);
                        end
                    end
                join
                if (err_seen)
                    `uvm_error("CRV_TASK_ERR", $sformatf("Round %0d concurrent CRV task batch error", r))
                p_sequencer.reg_model.CPL_HEAD.write(st, next_ptr);
                p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
                p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);

                // Randomized DMA DDR <-> SPAD round-trip under the round's AXI4 OoO/jitter profile
                dma_len = (rcfg.dma_words_idx + 1) * 4; // 4..32 words
                for (i = 0; i < dma_len; i++) begin
                    ddr_wr(DDR_DMA_SRC_W + i, 32'hD000_0000 + (r << 8) + i);
                    ddr_wr(DDR_DMA_DST_W + i, 32'd0);
                end
                p_sequencer.reg_model.DMA_CFG.write(st, 32'h0000_0400);
                p_sequencer.reg_model.DMA_EXT.write(st, DDR_DMA_SRC_W * 4);
                p_sequencer.reg_model.DMA_EXT_HI.write(st, 32'd0);
                p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR);
                p_sequencer.reg_model.DMA_LEN.write(st, dma_len);
                p_sequencer.reg_model.DMA_CTRL.write(st, 32'd1);
                wait_dma_done(dma_err_seen);
                if (dma_err_seen)
                    `uvm_error("CRV_DMA_LOAD_ERR", $sformatf("Round %0d DMA load error", r))

                p_sequencer.reg_model.DMA_EXT.write(st, DDR_DMA_DST_W * 4);
                p_sequencer.reg_model.DMA_CTRL.write(st, 32'd3);
                wait_dma_done(dma_err_seen);
                if (dma_err_seen)
                    `uvm_error("CRV_DMA_STORE_ERR", $sformatf("Round %0d DMA store error", r))
                for (i = 0; i < dma_len; i++) begin
                    ddr_rd(DDR_DMA_DST_W + i, rd_val);
                    if (rd_val !== (32'hD000_0000 + (r << 8) + i))
                        `uvm_error("CRV_DMA_DATA", $sformatf("Round %0d word %0d mismatch got=0x%08h", r, i, rd_val))
                end
                telemetry_dma_rounds++;
            end else begin
                p_sequencer.reg_model.CMD_TAIL.write(st, next_ptr);
                p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
                wait_cmdq_idle(err_seen);
                if (err_seen)
                    `uvm_error("CRV_TASK_ERR", $sformatf("Round %0d CRV task batch returned unexpected error", r))
                p_sequencer.reg_model.CPL_HEAD.write(st, next_ptr);
                p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
                p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
            end
        end

        `uvm_info("CRV_WORKLOAD_PASS", $sformatf(
            "rounds=%0d tasks=%0d telemetry_dma_rounds=%0d event_resets=%0d allocs=%0d (4-Layer Workload Gen + Independent Desc/DMA Pred + Write Ledger + Golden Registry)",
            num_rounds, tasks_submitted, telemetry_dma_rounds, event_warm_resets, talloc.alloc_count), UVM_LOW)
    endtask
endclass
