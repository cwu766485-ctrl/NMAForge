// P1 System Stress Virtual Sequence:
// - Phase 1: External DDR CMDQ + multi-engine interleaved execution + CMDQ/CPLQ
//            wrap-around + CPLQ full backpressure + IRQ W1C + partial host WSTRB.
// - Phase 2: DMA 4 KiB page-boundary crossing + narrow 32-bit burst +
//            4-outstanding Reactive AXI4 OoO RID load/store.
// - Phase 3: Fault x Engine x Recovery cross matrix (illegal opcode, SPAD write
//            protection, DMA AXI SLVERR, external descriptor DECERR, watchdog,
//            SW abort, warm reset recovery).
// - Phase 4: Seed-driven randomized multi-round stress loop.
class ai_p1_system_stress_seq extends uvm_sequence;
    `uvm_object_utils(ai_p1_system_stress_seq)
    `uvm_declare_p_sequencer(ai_accel_virtual_sequencer)

    ai_system_stress_coverage stress_cov;
    int unsigned random_rounds;

    function new(string name = "ai_p1_system_stress_seq");
        super.new(name);
        random_rounds = 4;
    endfunction

    protected task automatic axil_wr(bit [31:0] addr, bit [31:0] data, bit [3:0] strb = 4'hF);
        ai_axil_item req = ai_axil_item::type_id::create("axil_wr");
        req.is_write = 1'b1; req.addr = addr; req.data = data; req.strb = strb;
        start_item(req, -1, p_sequencer.axil_sqr);
        finish_item(req);
    endtask

    protected task automatic axil_rd(bit [31:0] addr, output bit [31:0] data);
        ai_axil_item req = ai_axil_item::type_id::create("axil_rd");
        req.is_write = 1'b0; req.addr = addr; req.strb = 4'hF;
        start_item(req, -1, p_sequencer.axil_sqr);
        finish_item(req);
        data = req.rdata;
    endtask

    protected task automatic cfg_axi4_slave(
        int unsigned ar_gap,
        int unsigned aw_gap,
        int unsigned r_gap,
        int unsigned w_gap,
        bit          jitter,
        bit          ooo_rd,
        int          rd_err_word = -1,
        int          wr_err_word = -1,
        int          rd_err_id   = -1,
        bit [1:0]    rd_resp     = 2'b10,
        bit [1:0]    wr_resp     = 2'b10,
        bit          allow_err   = 1'b0
    );
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("slv_cfg");
        item.cmd                     = AXI4_SLV_CFG;
        item.arready_gap             = ar_gap;
        item.awready_gap             = aw_gap;
        item.read_gap                = r_gap;
        item.wready_gap              = w_gap;
        item.jitter_enable           = jitter;
        item.ooo_read_enable         = ooo_rd;
        item.inject_read_error_word  = rd_err_word;
        item.inject_write_error_word = wr_err_word;
        item.inject_read_error_id    = rd_err_id;
        item.inject_read_resp_code   = rd_resp;
        item.inject_write_resp_code  = wr_resp;
        item.allow_m_axi_error       = allow_err;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
    endtask

    protected task automatic ddr_wr(int unsigned word_idx, bit [31:0] data);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("ddr_wr");
        item.cmd           = AXI4_SLV_WRITE_MEM;
        item.mem_word_addr = word_idx;
        item.mem_wdata     = data;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
    endtask

    protected task automatic ddr_rd(int unsigned word_idx, output bit [31:0] data, output int ooo_swaps);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("ddr_rd");
        item.cmd           = AXI4_SLV_READ_MEM;
        item.mem_word_addr = word_idx;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
        data      = item.mem_rdata;
        ooo_swaps = item.ooo_read_swaps;
    endtask

    protected task automatic write_ddr_desc(
        int unsigned ddr_base_word,
        int unsigned slot_idx,
        bit [7:0]    op,
        bit [15:0]   task_id,
        bit [31:0]   src0,
        bit [31:0]   src1,
        bit [31:0]   dst,
        bit [15:0]   m_sz,
        bit [15:0]   n_sz,
        bit [15:0]   len_or_k,
        bit [7:0]    ver = 8'd7
    );
        int unsigned base_w = ddr_base_word + slot_idx * 16;
        ddr_wr(base_w +  0, {task_id, 8'd0, op});
        ddr_wr(base_w +  1, src0);
        ddr_wr(base_w +  2, src1);
        ddr_wr(base_w +  3, 32'd0);
        ddr_wr(base_w +  4, dst);
        ddr_wr(base_w +  5, {n_sz, m_sz});
        ddr_wr(base_w +  6, {16'd0, len_or_k});
        ddr_wr(base_w +  7, 32'd0);
        ddr_wr(base_w +  8, 32'd0);
        ddr_wr(base_w +  9, 32'd0);
        ddr_wr(base_w + 10, 32'd0);
        ddr_wr(base_w + 11, 32'd0);
        ddr_wr(base_w + 12, 32'd0);
        ddr_wr(base_w + 13, 32'd0);
        ddr_wr(base_w + 14, 32'd0);
        ddr_wr(base_w + 15, {24'd0, ver});
    endtask

    protected task automatic wait_cmdq_idle(output bit err_seen);
        uvm_status_e   st;
        uvm_reg_data_t val;
        int unsigned   tries;
        err_seen = 1'b0;
        for (tries = 0; tries < 4000; tries++) begin
            p_sequencer.reg_model.STATUS.read(st, val);
            if (!val[0] && (val[1] || val[2])) begin
                err_seen = val[2];
                return;
            end
        end
        `uvm_fatal("P1_CMDQ_TIMEOUT", "Timed out waiting for CMDQ idle/done")
    endtask

    protected task automatic wait_dma_done(output bit err_seen);
        uvm_status_e   st;
        uvm_reg_data_t val;
        int unsigned   tries;
        err_seen = 1'b0;
        for (tries = 0; tries < 3000; tries++) begin
            p_sequencer.reg_model.DMA_STATUS.read(st, val);
            if (!val[0] && (val[1] || val[2])) begin
                err_seen = val[2];
                return;
            end
        end
        `uvm_fatal("P1_DMA_TIMEOUT", "Timed out waiting for DMA done/error")
    endtask

    task body();
        uvm_status_e   st;
        uvm_reg_data_t val, cpl_tail, cmd_head, q_status;
        bit [31:0]     spad_rd, ddr_val, expected_task_id;
        int            ooo_swaps;
        bit            err_seen, irq_seen;
        int unsigned   i, r, slot, next_ptr;

        localparam int unsigned DDR_CMDQ_WORD   = 128;  // 0x0200
        localparam bit [31:0]   DDR_CMDQ_ADDR   = 32'h0000_0200;
        localparam bit [31:0]   SPAD_CPLQ_ADDR  = 32'h0000_6000;
        localparam bit [31:0]   SPAD_A_ADDR     = 32'h0000_2000;
        localparam bit [31:0]   SPAD_B_ADDR     = 32'h0000_2100;
        localparam bit [31:0]   SPAD_Y_ADDR     = 32'h0000_2200;
        localparam bit [31:0]   SPAD_FP_A_ADDR  = 32'h0000_2400;
        localparam bit [31:0]   SPAD_FP_B_ADDR  = 32'h0000_2500;
        localparam bit [31:0]   SPAD_FP_Y_ADDR  = 32'h0000_2600;
        localparam bit [31:0]   SPAD_CNM_Y_ADDR = 32'h0000_2700;
        localparam bit [31:0]   SPAD_DMA_ADDR   = 32'h0000_3000;

        p_sequencer.sys_vif.wait_cycles(12);

        // ==================================================================
        // Phase 1: External DDR CMDQ + Multi-Engine Interleave + Ring Wrap +
        //          CPLQ Full Backpressure + Partial Host WSTRB + IRQ W1C
        // ==================================================================
        // Exercise partial byte-strobe writes on SPAD host window (4 lanes).
        axil_wr(CIMFORGE_SPAD_BASE + SPAD_A_ADDR, 32'h0000_0000, 4'hF);
        axil_wr(CIMFORGE_SPAD_BASE + SPAD_A_ADDR, 32'h0000_0001, 4'h1);
        axil_wr(CIMFORGE_SPAD_BASE + SPAD_A_ADDR, 32'h0000_0200, 4'h2);
        axil_wr(CIMFORGE_SPAD_BASE + SPAD_A_ADDR, 32'h0003_0000, 4'h4);
        axil_wr(CIMFORGE_SPAD_BASE + SPAD_A_ADDR, 32'h0400_0000, 4'h8);
        axil_rd(CIMFORGE_SPAD_BASE + SPAD_A_ADDR, spad_rd);
        if (spad_rd !== 32'h0403_0201)
            `uvm_error("P1_PARTIAL_WSTRB", $sformatf("Partial WSTRB SPAD mismatch: got=0x%08x exp=0x04030201", spad_rd))

        // Prepare operands for INT8 VDOT (0x10), CNM Banked VDOT (0x20, 4 groups = 16 words),
        // and FP16 Dot (0x51, up to 128 elements = 64 words) so SPAD scoreboard has 0 unknown reads.
        for (i = 0; i < 16; i++) begin
            axil_wr(CIMFORGE_SPAD_BASE + SPAD_A_ADDR + i*4, 32'h0101_0101);
            axil_wr(CIMFORGE_SPAD_BASE + SPAD_B_ADDR + i*4, 32'h0101_0101);
        end
        // FP16 1.0 = 0x3C00 -> two lanes 0x3C00_3C00; dot of 2 elements = 2.0 (FP32 0x4000_0000).
        for (i = 0; i < 64; i++) begin
            axil_wr(CIMFORGE_SPAD_BASE + SPAD_FP_A_ADDR + i*4, 32'h3c00_3c00);
            axil_wr(CIMFORGE_SPAD_BASE + SPAD_FP_B_ADDR + i*4, 32'h3c00_3c00);
        end

        // Configure 4-entry external DDR CMDQ and 4-entry SPAD CPLQ (max 3 unconsumed entries -> full backpressure).
        cfg_axi4_slave(.ar_gap(1), .aw_gap(1), .r_gap(1), .w_gap(1),
                       .jitter(1'b1), .ooo_rd(1'b0));
        p_sequencer.reg_model.IRQ_ENABLE.write(st, 32'd1);
        p_sequencer.reg_model.CMD_BASE.write(st, DDR_CMDQ_ADDR);
        p_sequencer.reg_model.CMD_HI.write(st, 32'd0);
        p_sequencer.reg_model.CMD_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'd1); // External DDR CMDQ
        p_sequencer.reg_model.CPL_BASE.write(st, SPAD_CPLQ_ADDR);
        p_sequencer.reg_model.CPL_HI.write(st, 32'd0);
        p_sequencer.reg_model.CPL_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CPL_TAIL.write(st, 32'd0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd0);

        // Submit 3 tasks without advancing CPLQ_HEAD -> fills 4-slot CPLQ (tail=3, head=0 => cpl_full=1).
        write_ddr_desc(DDR_CMDQ_WORD, 0, 8'h10, 16'hA001, SPAD_A_ADDR,    SPAD_B_ADDR,    SPAD_Y_ADDR,     1, 1, 1);
        write_ddr_desc(DDR_CMDQ_WORD, 1, 8'h20, 16'hA002, SPAD_A_ADDR,    SPAD_B_ADDR,    SPAD_CNM_Y_ADDR, 1, 1, 4);
        write_ddr_desc(DDR_CMDQ_WORD, 2, 8'h51, 16'hA003, SPAD_FP_A_ADDR, SPAD_FP_B_ADDR, SPAD_FP_Y_ADDR,  1, 1, 2);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd3);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        p_sequencer.sys_vif.wait_irq(2000, irq_seen);
        wait_cmdq_idle(err_seen);
        if (err_seen || !irq_seen)
            `uvm_error("P1_PHASE1_ERR", $sformatf("Phase 1 batch1 failed: err=%0b irq=%0b", err_seen, irq_seen))

        p_sequencer.reg_model.QUEUE_STATUS.read(st, q_status);
        if (!q_status[2])
            `uvm_error("P1_CPLQ_FULL", $sformatf("Expected QUEUE_STATUS.cpl_full=1 at 3/4 entries, got 0x%08x", q_status))

        // A submit while CPLQ is full must report ERR_CPL and preserve the
        // descriptor at CMDQ_HEAD for software retry after space is released.
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        write_ddr_desc(DDR_CMDQ_WORD, 3, 8'h10, 16'hA004,
                       SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR + 12, 1, 1, 1);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd0);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        p_sequencer.reg_model.CPL_TAIL.read(st, cpl_tail);
        p_sequencer.reg_model.CMD_HEAD.read(st, cmd_head);
        p_sequencer.reg_model.ERROR.read(st, val);
        if (!err_seen || cpl_tail !== 32'd3 || cmd_head !== 32'd3)
            `uvm_error("P1_CPLQ_FULL_STALL", $sformatf(
                "full-CPLQ submit must retain descriptor and tail, err=%0b CMDQ_HEAD=%0d CPLQ_TAIL=%0d",
                err_seen, cmd_head, cpl_tail))
        if (val[3:0] !== 4'd9)
            `uvm_error("P1_CPLQ_FULL_STALL", $sformatf("expected ERR_CPL=9, ERROR=0x%08h", val))

        // Free one entry, clear ERR_CPL and retry the retained descriptor.
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd1);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (err_seen) `uvm_error("P1_CPLQ_FULL_RECOVERY", "retried completion retired with error")
        p_sequencer.reg_model.CPL_TAIL.read(st, cpl_tail);
        if (cpl_tail !== 32'd0)
            `uvm_error("P1_CPLQ_FULL_RECOVERY", $sformatf("expected wrapped CPLQ_TAIL=0, got %0d", cpl_tail))
        axil_rd(CIMFORGE_SPAD_BASE + SPAD_CPLQ_ADDR + 32'h30, spad_rd);
        if (spad_rd !== {16'd0, 16'hA004})
            `uvm_error("P1_CPLQ_FULL_RECOVERY", $sformatf("pending completion task ID mismatch 0x%08h", spad_rd))
        `uvm_info("P1_CPLQ_FULL_RECOVERY_PASS", "ERR_CPL left CMDQ_HEAD unchanged while CPLQ was full; freeing one completion slot and ringing the doorbell retired the retained Task ID exactly once", UVM_LOW)

        // Consume two more entries, then submit two tasks across the ring edge.
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd3);

        write_ddr_desc(DDR_CMDQ_WORD, 0, 8'h10, 16'hA005, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR + 16, 1, 1, 1);
        write_ddr_desc(DDR_CMDQ_WORD, 1, 8'h51, 16'hA006, SPAD_FP_A_ADDR, SPAD_FP_B_ADDR, SPAD_FP_Y_ADDR + 4, 1, 1, 2);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd2);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (err_seen)
            `uvm_error("P1_WRAP_ERR", "Unexpected error during CMDQ/CPLQ wrap batch")

        p_sequencer.reg_model.CPL_TAIL.read(st, cpl_tail);
        if (cpl_tail !== 32'd2)
            `uvm_error("P1_CPLQ_WRAP", $sformatf("Expected CPLQ_TAIL=2 after wrap batch, got %0d", cpl_tail))
        axil_rd(CIMFORGE_SPAD_BASE + SPAD_FP_Y_ADDR + 4, spad_rd);
        if (spad_rd !== 32'h4000_0000)
            `uvm_error("P1_FP16_VAL", $sformatf("Wrapped FP16 dot mismatch: got=0x%08x exp=0x40000000", spad_rd))

        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd2);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);

        // Run three more complete trips around each four-entry ring. Consume
        // each completion only after checking its sequence and Task ID.
        for (r = 0; r < 12; r++) begin
            slot = (2 + r) % 4;
            next_ptr = (slot + 1) % 4;
            expected_task_id = 32'h0000_A100 + r;
            write_ddr_desc(DDR_CMDQ_WORD, slot, 8'h10,
                           expected_task_id[15:0], SPAD_A_ADDR, SPAD_B_ADDR,
                           SPAD_Y_ADDR + (r * 4), 1, 1, 1);
            p_sequencer.reg_model.CMD_TAIL.write(st, next_ptr);
            p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
            wait_cmdq_idle(err_seen);
            if (err_seen)
                `uvm_error("P1_REPEATED_WRAP", $sformatf("task %0d completed with an error", r))

            p_sequencer.reg_model.CPL_TAIL.read(st, cpl_tail);
            p_sequencer.reg_model.CMD_HEAD.read(st, cmd_head);
            if (cpl_tail !== next_ptr || cmd_head !== next_ptr)
                `uvm_error("P1_REPEATED_WRAP", $sformatf(
                    "task %0d pointers expected=%0d cmd_head=%0d cpl_tail=%0d",
                    r, next_ptr, cmd_head, cpl_tail))
            axil_rd(CIMFORGE_SPAD_BASE + SPAD_CPLQ_ADDR + slot*16, spad_rd);
            if (spad_rd !== {16'd0, expected_task_id[15:0]})
                `uvm_error("P1_TASK_ID", $sformatf(
                    "completion slot=%0d task_id word expected=0x%08h got=0x%08h",
                    slot, {16'd0, expected_task_id[15:0]}, spad_rd))
            axil_rd(CIMFORGE_SPAD_BASE + SPAD_CPLQ_ADDR + slot*16 + 4, spad_rd);
            if (spad_rd !== 32'd1)
                `uvm_error("P1_COMPLETION_WORD", $sformatf("slot=%0d status word expected=1 got=0x%08h", slot, spad_rd))
            axil_rd(CIMFORGE_SPAD_BASE + SPAD_CPLQ_ADDR + slot*16 + 8, spad_rd);
            if (spad_rd !== 32'd4)
                `uvm_error("P1_COMPLETION_WORD", $sformatf("slot=%0d result word expected=4 got=0x%08h", slot, spad_rd))
            axil_rd(CIMFORGE_SPAD_BASE + SPAD_CPLQ_ADDR + slot*16 + 12, spad_rd);
            if (spad_rd !== 32'd1)
                `uvm_error("P1_COMPLETION_WORD", $sformatf("slot=%0d element-count word expected=1 got=0x%08h", slot, spad_rd))
            p_sequencer.reg_model.CPL_HEAD.write(st, next_ptr);
            p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
            p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        end
        `uvm_info("P1_EXT_CMDQ_WRAP_PASS", "External DDR CMDQ/CPLQ completed three additional ring trips with pointer and Task ID checks; initial full-queue recovery and IRQ W1C passed", UVM_LOW)

        // ==================================================================
        // Phase 2: DMA 4 KiB Boundary + Narrow 32-bit Burst + OoO RID Stress
        // ==================================================================
        // 2a: 4 KiB boundary crossing at 0x0FE0 -> 0x1060 (32 words = 128B crossing 0x1000).
        for (i = 0; i < 32; i++) begin
            ddr_wr(1016 + i, 32'h4B00_0000 + i);
            ddr_wr(1272 + i, 32'd0);
        end
        cfg_axi4_slave(.ar_gap(2), .aw_gap(2), .r_gap(2), .w_gap(1),
                       .jitter(1'b1), .ooo_rd(1'b1));
        p_sequencer.reg_model.DMA_CFG.write(st, 32'h0000_0400);
        p_sequencer.reg_model.DMA_EXT.write(st, 32'h0000_0FE0);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR);
        p_sequencer.reg_model.DMA_LEN.write(st, 32'd32);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'd1);
        wait_dma_done(err_seen);
        if (err_seen) `uvm_error("P1_DMA_4K_LD", "DMA 4 KiB boundary load error")

        p_sequencer.reg_model.DMA_EXT.write(st, 32'h0000_13E0);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR);
        p_sequencer.reg_model.DMA_LEN.write(st, 32'd32);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'd3);
        wait_dma_done(err_seen);
        if (err_seen) `uvm_error("P1_DMA_4K_ST", "DMA 4 KiB boundary store error")
        for (i = 0; i < 32; i++) begin
            ddr_rd(1272 + i, ddr_val, ooo_swaps);
            if (ddr_val !== (32'h4B00_0000 + i))
                `uvm_error("P1_DMA_4K_DATA", $sformatf("4KiB word %0d mismatch: got=0x%08x", i, ddr_val))
        end

        // 2b: Narrow 32-bit burst at non-128-bit-aligned address 0x1504 -> 0x151C (1 word).
        ddr_wr(32'h1504 >> 2, 32'h5A11_2233);
        ddr_wr(32'h151C >> 2, 32'h0000_0000);
        p_sequencer.reg_model.DMA_EXT.write(st, 32'h0000_1504);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR + 32'h200);
        p_sequencer.reg_model.DMA_LEN.write(st, 32'd1);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'd1);
        wait_dma_done(err_seen);
        p_sequencer.reg_model.DMA_EXT.write(st, 32'h0000_151C);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR + 32'h200);
        p_sequencer.reg_model.DMA_LEN.write(st, 32'd1);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'd3);
        wait_dma_done(err_seen);
        ddr_rd(32'h151C >> 2, ddr_val, ooo_swaps);
        if (ddr_val !== 32'h5A11_2233)
            `uvm_error("P1_DMA_NARROW", $sformatf("Narrow burst mismatch: got=0x%08x", ddr_val))

        // 2c: 256-word 4-outstanding OoO RID DMA burst.
        for (i = 0; i < 256; i++) begin
            ddr_wr(2048 + i, 32'hC000_0000 + i);
            ddr_wr(2560 + i, 32'd0);
        end
        p_sequencer.reg_model.DMA_EXT.write(st, 2048 * 4);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR + 32'h400);
        p_sequencer.reg_model.DMA_LEN.write(st, 32'd256);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'd1);
        wait_dma_done(err_seen);
        p_sequencer.reg_model.DMA_EXT.write(st, 2560 * 4);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR + 32'h400);
        p_sequencer.reg_model.DMA_LEN.write(st, 32'd256);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'd3);
        wait_dma_done(err_seen);
        ddr_rd(2560 + 255, ddr_val, ooo_swaps);
        if (ddr_val !== 32'hC000_00FF || ooo_swaps <= 0)
            `uvm_error("P1_DMA_OOO", $sformatf("OoO DMA check failed: val=0x%08x swaps=%0d", ddr_val, ooo_swaps))

        `uvm_info("P1_DMA_BOUNDARY_PASS", $sformatf("DMA 4KiB crossing + narrow 32-bit + OoO (swaps=%0d) passed", ooo_swaps), UVM_LOW)

        // ==================================================================
        // Phase 3: Fault x Engine x Recovery Cross Matrix
        // ==================================================================
        // Align CMDQ/CPLQ head/tail pointers to slot 1 before Phase 3a..3j.
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'd1);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd1);
        p_sequencer.reg_model.CPL_TAIL.write(st, 32'd1);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd1);

        // 3a: Illegal opcode -> W1C continue
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_ILLEGAL_OP, P1_ENG_SCALAR, P1_REC_W1C_CONTINUE);
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0), .jitter(1'b0), .ooo_rd(1'b0));
        write_ddr_desc(DDR_CMDQ_WORD, 1, 8'hFE, 16'hE001, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR, 1, 1, 1);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd2);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_ILL_OP", "Expected error on illegal opcode 0xFE")
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd2);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3b: SPAD write protection violation -> W1C continue
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_PROT_VIOLATION, P1_ENG_SCALAR, P1_REC_W1C_CONTINUE);
        p_sequencer.reg_model.R0_BASE.write(st, 32'h0000_0000);
        p_sequencer.reg_model.R0_LIMIT.write(st, 32'h0000_5000);
        p_sequencer.reg_model.R0_PERM.write(st, 32'h0000_000D); // enable+exec+read, NO write
        p_sequencer.reg_model.R1_BASE.write(st, 32'h0000_6000);
        p_sequencer.reg_model.R1_LIMIT.write(st, 32'h0000_7000);
        p_sequencer.reg_model.R1_PERM.write(st, 32'h0000_000F); // allow CPLQ write
        write_ddr_desc(DDR_CMDQ_WORD, 2, 8'h10, 16'hE002, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR, 1, 1, 1);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd3);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_PROT_ERR", "Expected error on SPAD write-protection violation")
        p_sequencer.reg_model.R0_PERM.write(st, 32'd0);
        p_sequencer.reg_model.R1_PERM.write(st, 32'd0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd3);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3c: DMA AXI SLVERR -> W1C continue
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_AXI_SLVERR, P1_ENG_DMA, P1_REC_W1C_CONTINUE);
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0), .jitter(1'b0), .ooo_rd(1'b0),
                       .rd_err_word(2048), .rd_resp(2'b10), .allow_err(1'b1));
        p_sequencer.reg_model.DMA_EXT.write(st, 2048 * 4);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR);
        p_sequencer.reg_model.DMA_LEN.write(st, 32'd8);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'd1);
        wait_dma_done(err_seen);
        if (!err_seen) `uvm_error("P1_DMA_SLVERR", "Expected DMA error on injected AXI SLVERR")
        p_sequencer.reg_model.DMA_STATUS.write(st, 32'h0000_0006);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3d: External descriptor early-beat (beat 0) DECERR -> RLAST drain & W1C continue
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_AXI_DECERR, P1_ENG_FETCH, P1_REC_W1C_CONTINUE);
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0), .jitter(1'b0), .ooo_rd(1'b0),
                       .rd_err_word(DDR_CMDQ_WORD + 3*16 + 0), .rd_resp(2'b11), .allow_err(1'b1));
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd0);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_DESC_DECERR", "Expected error on external descriptor DECERR")
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0), .jitter(1'b0), .ooo_rd(1'b0), .allow_err(1'b0));
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3e: Watchdog timeout on active FP engine -> W1C continue
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_WATCHDOG, P1_ENG_FP, P1_REC_W1C_CONTINUE);
        p_sequencer.reg_model.WATCHDOG.write(st, 32'd3);
        write_ddr_desc(DDR_CMDQ_WORD, 0, 8'h51, 16'hE005, SPAD_FP_A_ADDR, SPAD_FP_B_ADDR, SPAD_FP_Y_ADDR, 1, 1, 64);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd1);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_WDG_ERR", "Expected watchdog error on long FP16 dot")
        p_sequencer.reg_model.WATCHDOG.write(st, 32'd0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd1);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3f: Software ABORT during active FP engine -> drain & recover
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_SW_ABORT, P1_ENG_FP, P1_REC_SW_ABORT);
        write_ddr_desc(DDR_CMDQ_WORD, 1, 8'h51, 16'hE006, SPAD_FP_A_ADDR, SPAD_FP_B_ADDR, SPAD_FP_Y_ADDR, 1, 1, 128);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd2);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        p_sequencer.sys_vif.wait_cycles(18);
        p_sequencer.reg_model.ABORT.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_ABORT_ERR", "Expected ERR_ABORT on active FP16 abort")
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd2);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3g: CNM SPAD write-protection violation -> W1C continue
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_PROT_VIOLATION, P1_ENG_CNM, P1_REC_W1C_CONTINUE);
        p_sequencer.reg_model.R0_BASE.write(st, 32'h0000_0000);
        p_sequencer.reg_model.R0_LIMIT.write(st, 32'h0000_5000);
        p_sequencer.reg_model.R0_PERM.write(st, 32'h0000_000D); // enable+exec+read, NO write
        p_sequencer.reg_model.R1_BASE.write(st, 32'h0000_6000);
        p_sequencer.reg_model.R1_LIMIT.write(st, 32'h0000_7000);
        p_sequencer.reg_model.R1_PERM.write(st, 32'h0000_000F); // allow CPLQ write
        write_ddr_desc(DDR_CMDQ_WORD, 2, 8'h20, 16'hE007, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_CNM_Y_ADDR, 1, 1, 4);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd3);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_CNM_PROT", "Expected error on CNM write-protection violation")
        p_sequencer.reg_model.R0_PERM.write(st, 32'd0);
        p_sequencer.reg_model.R1_PERM.write(st, 32'd0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd3);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3h: CNN (conv3x3) SPAD write-protection violation -> W1C continue
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_PROT_VIOLATION, P1_ENG_CNN, P1_REC_W1C_CONTINUE);
        p_sequencer.reg_model.R0_PERM.write(st, 32'h0000_000D);
        p_sequencer.reg_model.R1_PERM.write(st, 32'h0000_000F);
        write_ddr_desc(DDR_CMDQ_WORD, 3, 8'h16, 16'hE008, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR, 3, 3, 0, 8'd5);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd0);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_CNN_PROT_ERR", "Expected error on CNN write-protection violation")
        p_sequencer.reg_model.R0_PERM.write(st, 32'd0);
        p_sequencer.reg_model.R1_PERM.write(st, 32'd0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3i: KV-cache SPAD write-protection violation -> W1C continue
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_PROT_VIOLATION, P1_ENG_KV, P1_REC_W1C_CONTINUE);
        p_sequencer.reg_model.R0_PERM.write(st, 32'h0000_000D);
        p_sequencer.reg_model.R1_PERM.write(st, 32'h0000_000F);
        write_ddr_desc(DDR_CMDQ_WORD, 0, 8'h43, 16'hE009, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR, 1, 1, 4, 8'd5);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd1);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_KV_PROT_ERR", "Expected error on KV write-protection violation")
        p_sequencer.reg_model.R0_PERM.write(st, 32'd0);
        p_sequencer.reg_model.R1_PERM.write(st, 32'd0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd1);
        p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
        p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3j: SFU watchdog timeout -> warm reset recovery
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_WATCHDOG, P1_ENG_SFU, P1_REC_WARM_RESET);
        p_sequencer.reg_model.WATCHDOG.write(st, 32'd2);
        write_ddr_desc(DDR_CMDQ_WORD, 1, 8'h35, 16'hE00A, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR, 1, 1, 16, 8'd7);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd2);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_SFU_WDG_ERR", "Expected watchdog error on SFU op")
        p_sequencer.sys_vif.wait_cycles(10);
        p_sequencer.sys_vif.pulse_dut_reset(8, 1'b0);
        p_sequencer.reg_model.reset();
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3k: Illegal opcode -> warm reset recovery
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_ILLEGAL_OP, P1_ENG_SCALAR, P1_REC_WARM_RESET);
        p_sequencer.reg_model.CMD_BASE.write(st, DDR_CMDQ_ADDR);
        p_sequencer.reg_model.CMD_HI.write(st, 32'd0);
        p_sequencer.reg_model.CMD_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'd1);
        p_sequencer.reg_model.CPL_SIZE.write(st, 32'd0);
        write_ddr_desc(DDR_CMDQ_WORD, 0, 8'hFD, 16'hE00B, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR, 1, 1, 1);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd1);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_ILL_OP_RST", "Expected error on illegal opcode 0xFD before warm reset")
        p_sequencer.sys_vif.wait_cycles(10);
        p_sequencer.sys_vif.pulse_dut_reset(8, 1'b0);
        p_sequencer.reg_model.reset();
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3l: DMA AXI SLVERR -> warm reset recovery
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_AXI_SLVERR, P1_ENG_DMA, P1_REC_WARM_RESET);
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0), .jitter(1'b0), .ooo_rd(1'b0),
                       .rd_err_word(2048), .rd_resp(2'b10), .allow_err(1'b1));
        p_sequencer.reg_model.DMA_EXT.write(st, 2048 * 4);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_DMA_ADDR);
        p_sequencer.reg_model.DMA_LEN.write(st, 32'd8);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'd1);
        wait_dma_done(err_seen);
        if (!err_seen) `uvm_error("P1_DMA_SLVERR_RST", "Expected DMA error on AXI SLVERR before warm reset")
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0), .jitter(1'b0), .ooo_rd(1'b0), .allow_err(1'b0));
        p_sequencer.sys_vif.wait_cycles(10);
        p_sequencer.sys_vif.pulse_dut_reset(8, 1'b0);
        p_sequencer.reg_model.reset();
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3m: External descriptor beat-0 DECERR -> RLAST drain + warm reset recovery
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_AXI_DECERR, P1_ENG_FETCH, P1_REC_WARM_RESET);
        p_sequencer.reg_model.CMD_BASE.write(st, DDR_CMDQ_ADDR);
        p_sequencer.reg_model.CMD_HI.write(st, 32'd0);
        p_sequencer.reg_model.CMD_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'd1);
        p_sequencer.reg_model.CPL_SIZE.write(st, 32'd0);
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0), .jitter(1'b0), .ooo_rd(1'b0),
                       .rd_err_word(DDR_CMDQ_WORD), .rd_resp(2'b11), .allow_err(1'b1));
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd1);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_DESC_DECERR_RST", "Expected error on external descriptor DECERR before warm reset")
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0), .jitter(1'b0), .ooo_rd(1'b0), .allow_err(1'b0));
        p_sequencer.sys_vif.wait_cycles(10);
        p_sequencer.sys_vif.pulse_dut_reset(8, 1'b0);
        p_sequencer.reg_model.reset();
        if (stress_cov != null) stress_cov.finish_fault_case();

        // 3n: Matrix SPAD write-protection violation -> warm reset recovery (DDR preserved)
        if (stress_cov != null) stress_cov.begin_fault_case(P1_FAULT_PROT_VIOLATION, P1_ENG_MATRIX, P1_REC_WARM_RESET);
        p_sequencer.reg_model.R0_BASE.write(st, 32'h0000_0000);
        p_sequencer.reg_model.R0_LIMIT.write(st, 32'h0000_5000);
        p_sequencer.reg_model.R0_PERM.write(st, 32'h0000_000D);
        p_sequencer.reg_model.CMD_BASE.write(st, DDR_CMDQ_ADDR);
        p_sequencer.reg_model.CMD_HI.write(st, 32'd0);
        p_sequencer.reg_model.CMD_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'd1);
        p_sequencer.reg_model.CPL_SIZE.write(st, 32'd0);
        for (i = 0; i < 16; i++) begin
            axil_wr(CIMFORGE_SPAD_BASE + SPAD_A_ADDR + i*4, 32'h0101_0101);
            axil_wr(CIMFORGE_SPAD_BASE + SPAD_B_ADDR + i*4, 32'h0101_0101);
        end
        write_ddr_desc(DDR_CMDQ_WORD, 0, 8'h30, 16'hE00C, SPAD_A_ADDR, SPAD_B_ADDR, SPAD_Y_ADDR, 4, 4, 1);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd1);
        p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
        wait_cmdq_idle(err_seen);
        if (!err_seen) `uvm_error("P1_MATRIX_PROT_RST", "Expected error on Matrix write-protection before warm reset")
        p_sequencer.sys_vif.wait_cycles(10);
        p_sequencer.sys_vif.pulse_dut_reset(8, 1'b0);
        p_sequencer.reg_model.reset();
        if (stress_cov != null) stress_cov.finish_fault_case();
        `uvm_info("P1_FAULT_CROSS_PASS", $sformatf(
            "monitor-validated fault cases=%0d; measured fault x engine x recovery coverage=%.1f%%",
            stress_cov.fault_samples, stress_cov.p1_fault_recovery_cg.get_inst_coverage()), UVM_LOW)

        // ==================================================================
        // Phase 4: Seed-Driven Randomized Multi-Round Stress Loop
        // ==================================================================
        for (i = 0; i < 16; i++) begin
            axil_wr(CIMFORGE_SPAD_BASE + SPAD_A_ADDR + i*4, 32'h0101_0101);
            axil_wr(CIMFORGE_SPAD_BASE + SPAD_B_ADDR + i*4, 32'h0101_0101);
        end
        axil_wr(CIMFORGE_SPAD_BASE + SPAD_FP_A_ADDR, 32'h3c00_3c00);
        axil_wr(CIMFORGE_SPAD_BASE + SPAD_FP_B_ADDR, 32'h3c00_3c00);

        p_sequencer.reg_model.CMD_BASE.write(st, DDR_CMDQ_ADDR);
        p_sequencer.reg_model.CMD_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.CMD_TAIL.write(st, 32'd0);
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'd1);
        p_sequencer.reg_model.CPL_BASE.write(st, SPAD_CPLQ_ADDR);
        p_sequencer.reg_model.CPL_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CPL_TAIL.write(st, 32'd0);
        p_sequencer.reg_model.CPL_HEAD.write(st, 32'd0);

        for (r = 0; r < random_rounds; r++) begin
            int unsigned ar_g = $urandom_range(2, 0);
            int unsigned aw_g = $urandom_range(2, 0);
            int unsigned r_g  = $urandom_range(2, 0);
            int unsigned w_g  = $urandom_range(2, 0);
            int unsigned slot = r % 4;
            int unsigned next_tail = (r + 1) % 4;
            bit [7:0]    pick_op;
            bit [15:0]   pick_len;
            bit [31:0]   pick_s0, pick_s1, pick_dst;

            cfg_axi4_slave(.ar_gap(ar_g), .aw_gap(aw_g), .r_gap(r_g), .w_gap(w_g),
                           .jitter(1'b1), .ooo_rd(1'b1));
            case ($urandom_range(2, 0))
                0: begin pick_op = 8'h10; pick_len = 1; pick_s0 = SPAD_A_ADDR;    pick_s1 = SPAD_B_ADDR;    pick_dst = SPAD_Y_ADDR; end
                1: begin pick_op = 8'h20; pick_len = 4; pick_s0 = SPAD_A_ADDR;    pick_s1 = SPAD_B_ADDR;    pick_dst = SPAD_CNM_Y_ADDR; end
                default: begin pick_op = 8'h51; pick_len = 2; pick_s0 = SPAD_FP_A_ADDR; pick_s1 = SPAD_FP_B_ADDR; pick_dst = SPAD_FP_Y_ADDR; end
            endcase
            write_ddr_desc(DDR_CMDQ_WORD, slot, pick_op, 16'hB000 + r[15:0], pick_s0, pick_s1, pick_dst, 1, 1, pick_len);
            p_sequencer.reg_model.CMD_TAIL.write(st, next_tail);
            p_sequencer.reg_model.DOORBELL.write(st, 32'd1);
            wait_cmdq_idle(err_seen);
            if (err_seen)
                `uvm_error("P1_RAND_ERR", $sformatf("Random round %0d op=0x%02x failed", r, pick_op))
            p_sequencer.reg_model.CPL_HEAD.write(st, next_tail);
            p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
        end
        `uvm_info("P1_SYSTEM_STRESS_PASS", $sformatf("All P1 stress phases + %0d randomized rounds passed", random_rounds), UVM_LOW)
    endtask
endclass
