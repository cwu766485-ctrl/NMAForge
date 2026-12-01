// End-to-end top-level UVM sequence exercising NMAForge v1.7 Matrix (0x30/0x31/0x52/0x53),
// Queued DMA (0x60 Load, Store, and INT4 block-exponent expand_i4), and SFU streaming/core
// operators (0x32 Softmax, 0x39 Causal Softmax, 0x33 RMSNorm, 0x38 LayerNorm, 0x35 GELU,
// 0x37 SiLU) in strict_golden_mode with full-tensor Dual-Memory, Descriptor Predictor,
// Write Ledger, and DMA Predictor checking.
class ai_v17_matrix_sfu_qdma_e2e_seq extends uvm_sequence;
    `uvm_object_utils(ai_v17_matrix_sfu_qdma_e2e_seq)
    `uvm_declare_p_sequencer(ai_accel_virtual_sequencer)

    localparam bit [31:0] DDR_CMDQ_BYTE     = 32'h0000_0000;
    localparam int unsigned DDR_CMDQ_WORD   = 0;
    localparam int unsigned CMDQ_ENTRIES    = 16;

    localparam bit [31:0] DDR_QDMA_SRC_BYTE = 32'h0000_1000;
    localparam bit [31:0] DDR_QDMA_DST_BYTE = 32'h0000_1200;
    localparam bit [31:0] DDR_I4_SRC_BYTE   = 32'h0000_2000;
    localparam bit [31:0] DDR_MACRO40_BYTE  = 32'h0000_2800;
    localparam bit [31:0] DDR_MACRO41_BYTE  = 32'h0000_2900;
    localparam bit [31:0] DDR_MACRO42_BYTE  = 32'h0000_2A00;

    localparam bit [31:0] SPAD_CPLQ_ADDR    = 32'h0000_0400;
    localparam bit [31:0] SPAD_QDMA_BUF     = 32'h0000_1000;
    localparam bit [31:0] SPAD_I4_DST       = 32'h0000_1400;

    localparam bit [31:0] SPAD_MAT_A        = 32'h0000_2000;
    localparam bit [31:0] SPAD_MAT_B        = 32'h0000_2400;
    localparam bit [31:0] SPAD_MAT_BIAS     = 32'h0000_2800;
    localparam bit [31:0] SPAD_MAT_Y_30     = 32'h0000_3000;
    localparam bit [31:0] SPAD_MAT_Y_31     = 32'h0000_3400;
    localparam bit [31:0] SPAD_MAT_Y_52     = 32'h0000_3800;
    localparam bit [31:0] SPAD_MAT_Y_53_T   = 32'h0000_3C00;
    localparam bit [31:0] SPAD_MAT_Y_53_L   = 32'h0000_4000;

    localparam bit [31:0] SPAD_SFU_X        = 32'h0000_5000;
    localparam bit [31:0] SPAD_SFU_GAMMA    = 32'h0000_5100;
    localparam bit [31:0] SPAD_SFU_BETA     = 32'h0000_5200;
    localparam bit [31:0] SPAD_SFU_Y_32     = 32'h0000_5400;
    localparam bit [31:0] SPAD_SFU_Y_39     = 32'h0000_5500;
    localparam bit [31:0] SPAD_SFU_Y_33     = 32'h0000_5600;
    localparam bit [31:0] SPAD_SFU_Y_38     = 32'h0000_5700;
    localparam bit [31:0] SPAD_SFU_Y_35     = 32'h0000_5800;
    localparam bit [31:0] SPAD_SFU_Y_37     = 32'h0000_5900;

    localparam bit [31:0] SPAD_CNN_IN       = 32'h0000_6000;
    localparam bit [31:0] SPAD_CNN_W        = 32'h0000_6100;
    localparam bit [31:0] SPAD_CNN_Y_16     = 32'h0000_6200;
    localparam bit [31:0] SPAD_CNN_Y_17     = 32'h0000_6300;
    localparam bit [31:0] SPAD_MACRO_Y0     = 32'h0000_6400;
    localparam bit [31:0] SPAD_MACRO_Y1     = 32'h0000_6500;
    localparam bit [31:0] SPAD_MACRO_Y2     = 32'h0000_6600;

    int unsigned cmdq_tail_idx;
    int unsigned cplq_head_idx;

    function new(string name = "ai_v17_matrix_sfu_qdma_e2e_seq");
        super.new(name);
    endfunction

    protected task automatic axil_wr(bit [31:0] addr, bit [31:0] data, bit [3:0] strb = 4'hF);
        ai_axil_item req = ai_axil_item::type_id::create("v17_axil_wr");
        req.is_write = 1'b1; req.addr = addr; req.data = data; req.strb = strb;
        start_item(req, -1, p_sequencer.axil_sqr);
        finish_item(req);
        if (req.resp !== 2'b00)
            `uvm_fatal("V17_AXIL", $sformatf("write addr=0x%08h resp=%0h", addr, req.resp))
    endtask

    protected task automatic axil_rd(bit [31:0] addr, output bit [31:0] data);
        ai_axil_item req = ai_axil_item::type_id::create("v17_axil_rd");
        req.is_write = 1'b0; req.addr = addr; req.data = '0; req.strb = '0;
        start_item(req, -1, p_sequencer.axil_sqr);
        finish_item(req);
        if (req.resp !== 2'b00)
            `uvm_fatal("V17_AXIL", $sformatf("read addr=0x%08h resp=%0h", addr, req.resp))
        data = req.rdata;
    endtask

    protected task automatic spad_wr(bit [31:0] offset, bit [31:0] data);
        axil_wr(CIMFORGE_SPAD_BASE + offset, data);
    endtask

    protected task automatic ddr_wr(int unsigned word_idx, bit [31:0] data);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("v17_ddr_wr");
        item.cmd = AXI4_SLV_WRITE_MEM;
        item.mem_word_addr = word_idx;
        item.mem_wdata = data;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
    endtask

    protected task automatic ddr_rd(int unsigned word_idx, output bit [31:0] data);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("v17_ddr_rd");
        item.cmd = AXI4_SLV_READ_MEM;
        item.mem_word_addr = word_idx;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
        data = item.mem_rdata;
    endtask

    protected task automatic cfg_axi4(bit [1:0] ar_g, bit [1:0] aw_g, bit [1:0] r_g, bit [1:0] w_g, bit jit, bit ooo);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("v17_slv_cfg");
        item.cmd = AXI4_SLV_CFG;
        item.arready_gap = ar_g;
        item.awready_gap = aw_g;
        item.read_gap = r_g;
        item.wready_gap = w_g;
        item.jitter_enable = jit;
        item.ooo_read_enable = ooo;
        item.allow_m_axi_error = 1'b0;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
    endtask

    protected task automatic write_ddr_desc_raw(
        int unsigned base_w,
        bit [7:0]    op,
        bit [7:0]    flags,
        bit [15:0]   task_id,
        bit [31:0]   src0,
        bit [31:0]   src1,
        bit [31:0]   bias_base,
        bit [31:0]   dst,
        bit [15:0]   m_sz,
        bit [15:0]   n_sz,
        bit [15:0]   k_or_len,
        bit          bias_en,
        bit [31:0]   aux0,
        bit [4:0]    shift,
        bit [1:0]    act,
        bit [31:0]   src0_stride = 32'd0,
        bit [31:0]   src1_stride = 32'd0,
        bit [31:0]   dst_stride  = 32'd0,
        bit [15:0]   batch_count = 16'd0,
        bit [15:0]   head_count  = 16'd0,
        bit [15:0]   wait_mask   = 16'd0,
        bit [15:0]   signal_mask = 16'd0,
        bit [15:0]   clear_mask  = 16'd0,
        bit [7:0]    ver         = 8'd7
    );
        ddr_wr(base_w +  0, {task_id, 8'd0, op});
        ddr_wr(base_w +  1, src0);
        ddr_wr(base_w +  2, src1);
        ddr_wr(base_w +  3, bias_base);
        ddr_wr(base_w +  4, dst);
        ddr_wr(base_w +  5, {n_sz, m_sz});
        ddr_wr(base_w +  6, {16'd0, k_or_len});
        ddr_wr(base_w +  7, {24'd0, (flags | {7'd0, bias_en})});
        ddr_wr(base_w +  8, aux0);
        ddr_wr(base_w +  9, {25'd0, act, shift});
        ddr_wr(base_w + 10, src0_stride);
        ddr_wr(base_w + 11, src1_stride);
        ddr_wr(base_w + 12, dst_stride);
        ddr_wr(base_w + 13, {head_count, batch_count});
        ddr_wr(base_w + 14, {signal_mask, wait_mask});
        ddr_wr(base_w + 15, {clear_mask, 8'd0, ver});
    endtask

    protected task automatic write_ddr_desc(
        int unsigned slot_idx,
        bit [7:0]    op,
        bit [7:0]    flags,
        bit [15:0]   task_id,
        bit [31:0]   src0,
        bit [31:0]   src1,
        bit [31:0]   bias_base,
        bit [31:0]   dst,
        bit [15:0]   m_sz,
        bit [15:0]   n_sz,
        bit [15:0]   k_or_len,
        bit          bias_en,
        bit [31:0]   aux0,
        bit [4:0]    shift,
        bit [1:0]    act,
        bit [31:0]   src0_stride = 32'd0,
        bit [31:0]   src1_stride = 32'd0,
        bit [31:0]   dst_stride  = 32'd0,
        bit [15:0]   batch_count = 16'd0,
        bit [15:0]   head_count  = 16'd0,
        bit [15:0]   wait_mask   = 16'd0,
        bit [15:0]   signal_mask = 16'd0,
        bit [15:0]   clear_mask  = 16'd0,
        bit [7:0]    ver         = 8'd7
    );
        write_ddr_desc_raw(
            DDR_CMDQ_WORD + (slot_idx % CMDQ_ENTRIES) * 16,
            op, flags, task_id, src0, src1, bias_base, dst,
            m_sz, n_sz, k_or_len, bias_en, aux0, shift, act,
            src0_stride, src1_stride, dst_stride, batch_count, head_count,
            wait_mask, signal_mask, clear_mask, ver
        );
    endtask

    protected task automatic submit_and_wait(int unsigned num_tasks, string tag);
        uvm_status_e st;
        uvm_reg_data_t val;
        int unsigned tries;
        bit [31:0] cpl_w0, cpl_w1, cpl_w2, cpl_w3;
        int unsigned i;

        cmdq_tail_idx = (cmdq_tail_idx + num_tasks) % CMDQ_ENTRIES;
        p_sequencer.reg_model.CMD_TAIL.write(st, cmdq_tail_idx);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);

        for (tries = 0; tries < 20000; tries++) begin
            uvm_reg_data_t cpl_t;
            p_sequencer.reg_model.STATUS.read(st, val);
            p_sequencer.reg_model.CPL_TAIL.read(st, cpl_t);
            if (!val[0] && (cpl_t[31:0] == ((cplq_head_idx + num_tasks) % CMDQ_ENTRIES))) begin
                if (val[2])
                    `uvm_fatal("V17_E2E_ERR", $sformatf("%s reported STATUS.error=1 (0x%08h)", tag, val[31:0]))
                break;
            end
        end
        if (tries >= 20000)
            `uvm_fatal("V17_E2E_TIMEOUT", $sformatf("%s timed out waiting for CMDQ idle", tag))

        for (i = 0; i < num_tasks; i++) begin
            bit [31:0] cpl_addr = SPAD_CPLQ_ADDR + ((cplq_head_idx % CMDQ_ENTRIES) << 4);
            axil_rd(CIMFORGE_SPAD_BASE + cpl_addr + 32'd0,  cpl_w0);
            axil_rd(CIMFORGE_SPAD_BASE + cpl_addr + 32'd4,  cpl_w1);
            axil_rd(CIMFORGE_SPAD_BASE + cpl_addr + 32'd8,  cpl_w2);
            axil_rd(CIMFORGE_SPAD_BASE + cpl_addr + 32'd12, cpl_w3);
            if (cpl_w1[7:4] !== 4'd0)
                `uvm_fatal("V17_CPL_ERR", $sformatf(
                    "%s cpl[%0d] task_id=0x%04h err_code=%0d status=%0h result=0x%08h elements=%0d",
                    tag, i, cpl_w0[15:0], cpl_w1[7:4], cpl_w1[3:0], cpl_w2, cpl_w3))
            cplq_head_idx = (cplq_head_idx + 1) % CMDQ_ENTRIES;
        end
        p_sequencer.reg_model.CPL_HEAD.write(st, cplq_head_idx);
        `uvm_info("V17_STEP_PASS", $sformatf(
            "%s completed %0d task(s) cleanly (cmdq_tail=%0d cplq_head=%0d)",
            tag, num_tasks, cmdq_tail_idx, cplq_head_idx), UVM_LOW)
    endtask

    protected task automatic init_queues();
        uvm_status_e st;
        cmdq_tail_idx = 0;
        cplq_head_idx = 0;
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'h0);
        p_sequencer.reg_model.CMD_BASE.write(st, DDR_CMDQ_BYTE);
        p_sequencer.reg_model.CMD_HI.write(st, 32'h0);
        p_sequencer.reg_model.CMD_SIZE.write(st, CMDQ_ENTRIES);
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'h0);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'h0);
        p_sequencer.reg_model.CPL_BASE.write(st, SPAD_CPLQ_ADDR);
        p_sequencer.reg_model.CPL_HI.write(st, 32'h0);
        p_sequencer.reg_model.CPL_SIZE.write(st, CMDQ_ENTRIES);
        p_sequencer.reg_model.CPL_TAIL.write(st, 32'h0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'h0);
        // Enable external DDR CMDQ (bit 0=ext_cmdq), SPAD-resident CPLQ
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'h1);
    endtask

    protected task automatic seed_qdma_and_i4_ddr();
        int unsigned w;
        // 16 words of varied signed patterns for Queue DMA 0x60 Load & Store
        for (w = 0; w < 16; w++) begin
            ddr_wr((DDR_QDMA_SRC_BYTE >> 2) + w, 32'hA500_0000 ^ (w * 32'h0103_070D) ^ 32'h1357_9BDF);
            ddr_wr((DDR_QDMA_DST_BYTE >> 2) + w, 32'hDEAD_BEEF);
        end
        // 64 words (256B super-block) for INT4 block-exponent expand_i4:
        //   Words 0..3   (16B header): 30 nibbles of shift values (0..5)
        //   Words 4..63 (240B payload): 480 signed 4-bit nibbles (-8..+7)
        for (w = 0; w < 4; w++) begin
            bit [31:0] hdr_w = 32'd0;
            for (int nib = 0; nib < 8; nib++) begin
                int unsigned blk_id = w * 8 + nib;
                bit [3:0] sh = (blk_id < 30) ? bit'(blk_id % 5) : 4'd0;
                hdr_w[nib*4 +: 4] = sh;
            end
            ddr_wr((DDR_I4_SRC_BYTE >> 2) + w, hdr_w);
        end
        for (w = 4; w < 64; w++) begin
            bit [31:0] pay_w = 32'd0;
            for (int nib = 0; nib < 8; nib++) begin
                int signed v = ((w * 7 + nib * 5) % 15) - 7; // -7..+7
                pay_w[nib*4 +: 4] = v[3:0];
            end
            ddr_wr((DDR_I4_SRC_BYTE >> 2) + w, pay_w);
        end
    endtask

    protected task automatic seed_matrix_and_sfu_spad();
        int unsigned w;
        // Seed Matrix A (64 words = 256B) and Matrix B (64 words = 256B) with rich signed INT8
        for (w = 0; w < 64; w++) begin
            bit [7:0] a0 = ((w * 5 + 1) % 21) - 10;
            bit [7:0] a1 = ((w * 7 + 3) % 21) - 10;
            bit [7:0] a2 = ((w * 3 + 9) % 21) - 10;
            bit [7:0] a3 = ((w * 11 + 2) % 21) - 10;
            bit [7:0] b0 = ((w * 9 + 4) % 19) - 9;
            bit [7:0] b1 = ((w * 5 + 8) % 19) - 9;
            bit [7:0] b2 = ((w * 13 + 1) % 19) - 9;
            bit [7:0] b3 = ((w * 7 + 6) % 19) - 9;
            spad_wr(SPAD_MAT_A + w * 4, {a3, a2, a1, a0});
            spad_wr(SPAD_MAT_B + w * 4, {b3, b2, b1, b0});
        end
        // Seed Matrix Bias (16 int32 words)
        for (w = 0; w < 16; w++) begin
            int signed bv = (int'(w) - 7) * 16;
            spad_wr(SPAD_MAT_BIAS + w * 4, bv[31:0]);
        end
        // Seed SFU inputs (16 x int32 = 16 words = 64B): mix of negative, zero, small/large positive
        // (Q15 for Softmax/RMSNorm/LayerNorm, Q8.8 for GELU/SiLU)
        begin
            int signed sfu_x_vals[16] = '{
                -32'sd768, -32'sd512, -32'sd256, -32'sd128,
                -32'sd64,  -32'sd16,   32'sd0,    32'sd32,
                 32'sd96,   32'sd160,  32'sd256,  32'sd384,
                 32'sd512,  32'sd640,  32'sd768,  32'sd896
            };
            int signed sfu_g_vals[16] = '{
                 32'sd32768, 32'sd34000, 32'sd31000, 32'sd36000,
                 32'sd29000, 32'sd33000, 32'sd32768, 32'sd35000,
                 32'sd32000, 32'sd37000, 32'sd30000, 32'sd33500,
                 32'sd32768, 32'sd38000, 32'sd28000, 32'sd32768
            };
            int signed sfu_b_vals[16] = '{
                -32'sd320,  32'sd160, -32'sd240,  32'sd400,
                 32'sd0,   -32'sd160,  32'sd320, -32'sd80,
                 32'sd240, -32'sd400,  32'sd120, -32'sd200,
                 32'sd360, -32'sd120,  32'sd80,   32'sd160
            };
            for (w = 0; w < 16; w++) begin
                spad_wr(SPAD_SFU_X     + w * 4, sfu_x_vals[w][31:0]);
                spad_wr(SPAD_SFU_GAMMA + w * 4, sfu_g_vals[w][31:0]);
                spad_wr(SPAD_SFU_BETA  + w * 4, sfu_b_vals[w][31:0]);
            end
        end
        // Seed CNN 5x5 input pixels (25 words, signed INT8 in bits[7:0]) & 3x3 weights (9 words)
        for (w = 0; w < 25; w++) begin
            int signed pv = ((int'(w) * 7 + 3) % 25) - 12;
            spad_wr(SPAD_CNN_IN + w * 4, {24'd0, pv[7:0]});
        end
        for (w = 0; w < 9; w++) begin
            int signed wv = ((int'(w) * 5 + 1) % 11) - 5;
            spad_wr(SPAD_CNN_W + w * 4, {24'd0, wv[7:0]});
        end
        // Seed external DDR child descriptor lists for Macro 0x40, 0x41, 0x42 (3 children each, 64B-aligned)
        // Macro 0x40 children: 0x10 (INT8 VDOT) + 0x35 (SFU GELU) + 0x36 (SFU Requant)
        write_ddr_desc_raw(
            (DDR_MACRO40_BYTE >> 2) + 0, 8'h10, 8'h00, 16'h7601,
            SPAD_MAT_A, SPAD_MAT_B, 32'd0, SPAD_MACRO_Y0,
            16'd1, 16'd1, 16'd4, 1'b0, 32'd0, 5'd1, 2'd0
        );
        write_ddr_desc_raw(
            (DDR_MACRO40_BYTE >> 2) + 16, 8'h35, 8'h00, 16'h7602,
            SPAD_SFU_X, 32'd0, 32'd0, SPAD_MACRO_Y1,
            16'd0, 16'd0, 16'd8, 1'b0, 32'd0, 5'd0, 2'd0
        );
        write_ddr_desc_raw(
            (DDR_MACRO40_BYTE >> 2) + 32, 8'h36, 8'h00, 16'h7603,
            SPAD_MACRO_Y1, 32'd0, 32'd0, SPAD_MACRO_Y2,
            16'd0, 16'd0, 16'd8, 1'b0, 32'd0, 5'd2, 2'd0
        );
        // Macro 0x41 children: 0x32 (SFU Softmax) + 0x34 (SFU Residual) + 0x33 (SFU RMSNorm)
        write_ddr_desc_raw(
            (DDR_MACRO41_BYTE >> 2) + 0, 8'h32, 8'h00, 16'h7611,
            SPAD_SFU_X, 32'd0, 32'd0, SPAD_MACRO_Y1,
            16'd0, 16'd0, 16'd8, 1'b0, 32'd0, 5'd0, 2'd0
        );
        write_ddr_desc_raw(
            (DDR_MACRO41_BYTE >> 2) + 16, 8'h34, 8'h00, 16'h7612,
            SPAD_MACRO_Y1, SPAD_SFU_BETA, 32'd0, SPAD_MACRO_Y2,
            16'd0, 16'd0, 16'd8, 1'b0, 32'd0, 5'd0, 2'd0
        );
        write_ddr_desc_raw(
            (DDR_MACRO41_BYTE >> 2) + 32, 8'h33, 8'h00, 16'h7613,
            SPAD_SFU_X, SPAD_SFU_GAMMA, 32'd0, SPAD_MACRO_Y0,
            16'd0, 16'd0, 16'd8, 1'b0, 32'd0, 5'd0, 2'd0
        );
        // Macro 0x42 children: 0x16 (CNN Conv3x3) + 0x17 (CNN DWConv3x3) + 0x37 (SFU SiLU)
        write_ddr_desc_raw(
            (DDR_MACRO42_BYTE >> 2) + 0, 8'h16, 8'h00, 16'h7621,
            SPAD_CNN_IN, SPAD_CNN_W, 32'd0, SPAD_MACRO_Y0,
            16'd5, 16'd5, 16'd0, 1'b0, 32'd0, 5'd0, 2'd0
        );
        write_ddr_desc_raw(
            (DDR_MACRO42_BYTE >> 2) + 16, 8'h17, 8'h00, 16'h7622,
            SPAD_CNN_IN, SPAD_CNN_W, 32'd0, SPAD_MACRO_Y1,
            16'd5, 16'd5, 16'd0, 1'b0, 32'd0, 5'd0, 2'd0
        );
        write_ddr_desc_raw(
            (DDR_MACRO42_BYTE >> 2) + 32, 8'h37, 8'h00, 16'h7623,
            SPAD_SFU_X, 32'd0, 32'd0, SPAD_MACRO_Y2,
            16'd0, 16'd0, 16'd8, 1'b0, 32'd0, 5'd0, 2'd0
        );
    endtask

    task body();
        int unsigned w;
        bit [31:0] got_ddr, exp_ddr;

        cfg_axi4(2'd1, 2'd1, 2'd1, 2'd1, 1'b1, 1'b1);
        init_queues();
        seed_qdma_and_i4_ddr();
        seed_matrix_and_sfu_spad();

        // ---------------------------------------------------------------------
        // Phase 1: Queued DMA (0x60) Load, Store (verified by DMA Predictor),
        // and INT4 Block-Exponent expand_i4 (256B -> 480B)
        // ---------------------------------------------------------------------
        // 1a. Queue DMA Load: DDR_QDMA_SRC_BYTE -> SPAD_QDMA_BUF (16 words)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h60), .flags(8'h00), .task_id(16'h7101),
            .src0(DDR_QDMA_SRC_BYTE), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_QDMA_BUF), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "QDMA_0x60_LOAD");

        // 1b. Queue DMA Store: SPAD_QDMA_BUF -> DDR_QDMA_DST_BYTE (16 words)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h60), .flags(8'h01), .task_id(16'h7102),
            .src0(DDR_QDMA_DST_BYTE), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_QDMA_BUF), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "QDMA_0x60_STORE");
        for (w = 0; w < 16; w++) begin
            ddr_rd((DDR_QDMA_SRC_BYTE >> 2) + w, exp_ddr);
            ddr_rd((DDR_QDMA_DST_BYTE >> 2) + w, got_ddr);
            if (got_ddr !== exp_ddr)
                `uvm_fatal("V17_QDMA_LOOPBACK", $sformatf(
                    "QDMA Store loopback mismatch word=%0d got=0x%08h exp=0x%08h", w, got_ddr, exp_ddr))
        end

        // 1c. Queue DMA expand_i4 Load: DDR_I4_SRC_BYTE (64 words = 1 super-block) -> SPAD_I4_DST (120 words)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h60), .flags(8'h02), .task_id(16'h7103),
            .src0(DDR_I4_SRC_BYTE), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_I4_DST), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd64),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "QDMA_0x60_EXPAND_I4");

        // ---------------------------------------------------------------------
        // Phase 2: Matrix Engine Golden Sweep (0x30, 0x31, 0x52, 0x53 tile & linear)
        // ---------------------------------------------------------------------
        // 2a. Matrix 0x30 GEMM (16x16x4, bias + ReLU, shift=3)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h30), .flags(8'h00), .task_id(16'h7201),
            .src0(SPAD_MAT_A), .src1(SPAD_MAT_B), .bias_base(SPAD_MAT_BIAS),
            .dst(SPAD_MAT_Y_30), .m_sz(16'd16), .n_sz(16'd16), .k_or_len(16'd4),
            .bias_en(1'b1), .aux0(32'd0), .shift(5'd3), .act(2'd1)
        );
        submit_and_wait(1, "MATRIX_0x30_GEMM");

        // 2b. Matrix 0x31 Batch GEMM (2 batches x 8x8x4, batch_count=2, no bias, shift=2)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h31), .flags(8'h00), .task_id(16'h7202),
            .src0(SPAD_MAT_A), .src1(SPAD_MAT_B), .bias_base(32'd0),
            .dst(SPAD_MAT_Y_31), .m_sz(16'd8), .n_sz(16'd8), .k_or_len(16'd4),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd2), .act(2'd0),
            .batch_count(16'd2), .head_count(16'd1)
        );
        submit_and_wait(1, "MATRIX_0x31_BATCH_GEMM");

        // 2c. Matrix 0x52 GEMV K-fold (M=4, N=16, K=16, bias + ReLU, shift=3)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h52), .flags(8'h00), .task_id(16'h7203),
            .src0(SPAD_MAT_A), .src1(SPAD_MAT_B), .bias_base(SPAD_MAT_BIAS),
            .dst(SPAD_MAT_Y_52), .m_sz(16'd4), .n_sz(16'd16), .k_or_len(16'd16),
            .bias_en(1'b1), .aux0(32'd0), .shift(5'd3), .act(2'd1)
        );
        submit_and_wait(1, "MATRIX_0x52_GEMV_KFOLD");

        // 2d. Matrix 0x53 Fused GEMM Requant Tile-A (16x16x4, 4x4 tile-packed, scale=3, shift=4)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h53), .flags(8'h00), .task_id(16'h7204),
            .src0(SPAD_MAT_A), .src1(SPAD_MAT_B), .bias_base(SPAD_MAT_BIAS),
            .dst(SPAD_MAT_Y_53_T), .m_sz(16'd16), .n_sz(16'd16), .k_or_len(16'd4),
            .bias_en(1'b1), .aux0(32'h0000_0003), .shift(5'd4), .act(2'd0)
        );
        submit_and_wait(1, "MATRIX_0x53_TILE_PACKED");

        // 2e. Matrix 0x53 Fused GEMM Requant Tile-A Linearized (aux0[7]=1, dst_stride=0)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h53), .flags(8'h00), .task_id(16'h7205),
            .src0(SPAD_MAT_A), .src1(SPAD_MAT_B), .bias_base(SPAD_MAT_BIAS),
            .dst(SPAD_MAT_Y_53_L), .m_sz(16'd16), .n_sz(16'd16), .k_or_len(16'd4),
            .bias_en(1'b1), .aux0(32'h0000_0083), .shift(5'd4), .act(2'd0),
            .dst_stride(32'd0)
        );
        submit_and_wait(1, "MATRIX_0x53_LINEARIZED");

        // ---------------------------------------------------------------------
        // Phase 3: SFU Streaming & Core Golden Sweep (0x32, 0x39, 0x33, 0x38, 0x35, 0x37)
        // ---------------------------------------------------------------------
        // 3a. SFU 0x32 Softmax Q15 (len=16, hits streaming SFU)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h32), .flags(8'h00), .task_id(16'h7301),
            .src0(SPAD_SFU_X), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_SFU_Y_32), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "SFU_0x32_SOFTMAX");

        // 3b. SFU 0x39 Causal Softmax Q15 (len=16, aux0=9 -> mask lanes 10..15)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h39), .flags(8'h00), .task_id(16'h7302),
            .src0(SPAD_SFU_X), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_SFU_Y_39), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd9), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "SFU_0x39_CAUSAL_SOFTMAX");

        // 3c. SFU 0x33 RMSNorm Q15 (len=16, with gamma)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h33), .flags(8'h00), .task_id(16'h7303),
            .src0(SPAD_SFU_X), .src1(SPAD_SFU_GAMMA), .bias_base(32'd0),
            .dst(SPAD_SFU_Y_33), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "SFU_0x33_RMSNORM");

        // 3d. SFU 0x38 LayerNorm Q15 (len=16, with gamma + beta, hits streaming SFU)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h38), .flags(8'h00), .task_id(16'h7304),
            .src0(SPAD_SFU_X), .src1(SPAD_SFU_GAMMA), .bias_base(SPAD_SFU_BETA),
            .dst(SPAD_SFU_Y_38), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b1), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "SFU_0x38_LAYERNORM");

        // 3e. SFU 0x35 GELU Q8.8 (len=16, hits streaming SFU)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h35), .flags(8'h00), .task_id(16'h7305),
            .src0(SPAD_SFU_X), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_SFU_Y_35), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "SFU_0x35_GELU");

        // 3f. SFU 0x37 SiLU Q8.8 (len=16, hits core SFU)
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h37), .flags(8'h00), .task_id(16'h7306),
            .src0(SPAD_SFU_X), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_SFU_Y_37), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "SFU_0x37_SILU");

        // ---------------------------------------------------------------------
        // Phase 4: Concurrent Queue DMA (0x60) + Matrix (0x30) + SFU (0x35)
        //          to exercise multi-engine parallel dispatch with QDMA
        // ---------------------------------------------------------------------
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx + 0), .op(8'h30), .flags(8'h00), .task_id(16'h7401),
            .src0(SPAD_MAT_A), .src1(SPAD_MAT_B), .bias_base(SPAD_MAT_BIAS),
            .dst(SPAD_MAT_Y_30), .m_sz(16'd16), .n_sz(16'd16), .k_or_len(16'd4),
            .bias_en(1'b1), .aux0(32'd0), .shift(5'd3), .act(2'd1)
        );
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx + 1), .op(8'h35), .flags(8'h00), .task_id(16'h7402),
            .src0(SPAD_SFU_X), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_SFU_Y_35), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx + 2), .op(8'h60), .flags(8'h00), .task_id(16'h7403),
            .src0(DDR_QDMA_SRC_BYTE), .src1(32'd0), .bias_base(32'd0),
            .dst(SPAD_QDMA_BUF), .m_sz(16'd0), .n_sz(16'd0), .k_or_len(16'd16),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(3, "PARALLEL_MATRIX_SFU_QDMA");

        // ---------------------------------------------------------------------
        // Phase 5: CNN 3x3 Linebuffer Golden Sweep (0x16 Conv3x3, 0x17 DWConv3x3)
        // ---------------------------------------------------------------------
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h16), .flags(8'h00), .task_id(16'h7501),
            .src0(SPAD_CNN_IN), .src1(SPAD_CNN_W), .bias_base(32'd0),
            .dst(SPAD_CNN_Y_16), .m_sz(16'd5), .n_sz(16'd5), .k_or_len(16'd0),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "CNN_0x16_CONV3X3");

        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h17), .flags(8'h00), .task_id(16'h7502),
            .src0(SPAD_CNN_IN), .src1(SPAD_CNN_W), .bias_base(32'd0),
            .dst(SPAD_CNN_Y_17), .m_sz(16'd5), .n_sz(16'd5), .k_or_len(16'd0),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "CNN_0x17_DWCONV3X3");

        // ---------------------------------------------------------------------
        // Phase 6: Macro Orchestration Golden Sweep (0x40, 0x41, 0x42)
        //          flags[3]=1 selects external DDR child descriptor lists
        // ---------------------------------------------------------------------
        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h40), .flags(8'h08), .task_id(16'h7600),
            .src0(DDR_MACRO40_BYTE), .src1(32'd0), .bias_base(32'd0),
            .dst(32'd0), .m_sz(16'd1), .n_sz(16'd1), .k_or_len(16'd3),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "MACRO_0x40_TRANSFORMER");

        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h41), .flags(8'h08), .task_id(16'h7610),
            .src0(DDR_MACRO41_BYTE), .src1(32'd0), .bias_base(32'd0),
            .dst(32'd0), .m_sz(16'd1), .n_sz(16'd1), .k_or_len(16'd3),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "MACRO_0x41_MHA_CHAIN");

        write_ddr_desc(
            .slot_idx(cmdq_tail_idx), .op(8'h42), .flags(8'h08), .task_id(16'h7620),
            .src0(DDR_MACRO42_BYTE), .src1(32'd0), .bias_base(32'd0),
            .dst(32'd0), .m_sz(16'd1), .n_sz(16'd1), .k_or_len(16'd3),
            .bias_en(1'b0), .aux0(32'd0), .shift(5'd0), .act(2'd0)
        );
        submit_and_wait(1, "MACRO_0x42_FFN_CNN_SILU");

        `uvm_info("V17_MATRIX_SFU_QDMA_E2E_PASS",
            "All Matrix (0x30/0x31/0x52/0x53), QDMA (0x60 load/store/expand_i4), SFU (0x32/0x39/0x33/0x38/0x35/0x37), CNN (0x16/0x17), and Macro (0x40/0x41/0x42) E2E scenarios passed",
            UVM_LOW)
    endtask
endclass
