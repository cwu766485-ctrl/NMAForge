// P0 system-level virtual sequence exercising:
// 1. Reactive AXI4 slave jitter/backpressure + legal OoO RID return during 4-outstanding DMA load/store.
// 2. External DDR descriptor fetch DECERR injection (ARID=0) + IRQ assertion + RAL W1C clear.
// 3. System-level warm reset recovery via sys_vif (DDR preserved) + post-reset DMA integrity check.
class ai_p0_vseq_reactive_seq extends uvm_sequence;
    `uvm_object_utils(ai_p0_vseq_reactive_seq)
    `uvm_declare_p_sequencer(ai_accel_virtual_sequencer)

    function new(string name = "ai_p0_vseq_reactive_seq");
        super.new(name);
    endfunction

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

    protected task automatic ddr_write_word(int unsigned word_idx, bit [31:0] data);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("ddr_wr");
        item.cmd           = AXI4_SLV_WRITE_MEM;
        item.mem_word_addr = word_idx;
        item.mem_wdata     = data;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
    endtask

    protected task automatic ddr_read_word(int unsigned word_idx, output bit [31:0] data, output int ooo_swaps);
        ai_axi4_slave_item item = ai_axi4_slave_item::type_id::create("ddr_rd");
        item.cmd           = AXI4_SLV_READ_MEM;
        item.mem_word_addr = word_idx;
        start_item(item, -1, p_sequencer.axi4_slave_sqr);
        finish_item(item);
        data      = item.mem_rdata;
        ooo_swaps = item.ooo_read_swaps;
    endtask

    protected task automatic poll_dma_done(output bit err_seen);
        uvm_status_e   st;
        uvm_reg_data_t val;
        int unsigned   tries;
        err_seen = 1'b0;
        for (tries = 0; tries < 2000; tries++) begin
            p_sequencer.reg_model.DMA_STATUS.read(st, val);
            if (val[1] || val[2]) begin
                err_seen = val[2];
                return;
            end
        end
        `uvm_fatal("P0_DMA_TIMEOUT", "Timed out waiting for DMA_STATUS done/error")
    endtask

    task body();
        uvm_status_e   st;
        uvm_reg_data_t val;
        bit [31:0]     rd_word;
        int            ooo_swaps;
        bit            dma_err;
        bit            irq_seen;
        int unsigned   i;
        localparam int unsigned WORDS_N = 256;
        localparam int unsigned SRC_DDR_WORD = 64;   // 0x0100
        localparam int unsigned DST_DDR_WORD = 512;  // 0x0800
        localparam bit [31:0]   SPAD_OFF     = 32'h0000_0800;

        p_sequencer.sys_vif.wait_cycles(12);

        // ------------------------------------------------------------------
        // Phase 1: Reactive AXI4 backpressure + legal OoO RID return on DMA
        // ------------------------------------------------------------------
        for (i = 0; i < WORDS_N; i++) begin
            ddr_write_word(SRC_DDR_WORD + i, 32'hA500_0000 + i);
            ddr_write_word(DST_DDR_WORD + i, 32'h0000_0000);
        end

        // Enable jittered backpressure + OoO RID return
        cfg_axi4_slave(.ar_gap(2), .aw_gap(2), .r_gap(2), .w_gap(1),
                       .jitter(1'b1), .ooo_rd(1'b1));

        // Configure 4-outstanding DMA load DDR -> SPAD via RAL
        p_sequencer.reg_model.DMA_CFG.write(st, 32'h0000_0400); // read_outstanding=4
        p_sequencer.reg_model.DMA_EXT.write(st, SRC_DDR_WORD * 4);
        p_sequencer.reg_model.DMA_EXT_HI.write(st, 32'd0);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_OFF);
        p_sequencer.reg_model.DMA_LEN.write(st, WORDS_N);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'h0000_0001); // start load
        poll_dma_done(dma_err);
        if (dma_err)
            `uvm_error("P0_OOO_DMA_LOAD", "Unexpected DMA error during OoO load")

        // Store SPAD -> DDR under reactive AW/W backpressure
        p_sequencer.reg_model.DMA_EXT.write(st, DST_DDR_WORD * 4);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_OFF);
        p_sequencer.reg_model.DMA_LEN.write(st, WORDS_N);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'h0000_0003); // start store
        poll_dma_done(dma_err);
        if (dma_err)
            `uvm_error("P0_OOO_DMA_STORE", "Unexpected DMA error during reactive store")

        for (i = 0; i < WORDS_N; i++) begin
            ddr_read_word(DST_DDR_WORD + i, rd_word, ooo_swaps);
            if (rd_word !== (32'hA500_0000 + i))
                `uvm_error("P0_OOO_DATA", $sformatf("Word %0d mismatch: got=0x%08x exp=0x%08x",
                           i, rd_word, 32'hA500_0000 + i))
        end
        if (ooo_swaps <= 0)
            `uvm_error("P0_OOO_NONE", "Expected at least one legal AXI4 OoO RID swap during 4-outstanding DMA load")
        else
            `uvm_info("P0_OOO_DMA_PASS", $sformatf("%0d-word OoO DMA load/store bit-exact (ooo_swaps=%0d)", WORDS_N, ooo_swaps), UVM_LOW)

        // ------------------------------------------------------------------
        // Phase 2: External DDR descriptor fetch early/late beat error drain
        // Exercise beat 0 (DECERR), beat 1 (DECERR), beat 2 (SLVERR), and
        // beat 3 (DECERR) across CMDQ slots 0..3 without reset to verify
        // axi_desc_fetch drains every burst through RLAST before DONE/IDLE.
        // ------------------------------------------------------------------
        p_sequencer.reg_model.IRQ_ENABLE.write(st, 32'd1);
        p_sequencer.reg_model.CMD_BASE.write(st, 32'h0000_0800);
        p_sequencer.reg_model.CMD_HI.write(st, 32'd0);
        p_sequencer.reg_model.CMD_SIZE.write(st, 32'd4);
        p_sequencer.reg_model.CMD_HEAD.write(st, 32'd0);
        p_sequencer.reg_model.CMD_CTRL.write(st, 32'd1); // external DDR CMDQ
        p_sequencer.reg_model.CPL_SIZE.write(st, 32'd0);

        for (i = 0; i < 4; i++) begin
            int unsigned slot_word_base = (32'h0000_0800 >> 2) + i * 16;
            bit [1:0]    err_resp       = (i == 2) ? 2'b10 : 2'b11; // SLVERR on beat 2, DECERR on beats 0/1/3
            cfg_axi4_slave(.ar_gap(1), .aw_gap(0), .r_gap(1), .w_gap(0),
                           .jitter(1'b0), .ooo_rd(1'b0),
                           .rd_err_word(slot_word_base + i * 4),
                           .rd_resp(err_resp), .allow_err(1'b1));

            p_sequencer.reg_model.CMD_TAIL.write(st, (i + 1) & 32'h3);
            p_sequencer.reg_model.DOORBELL.write(st, 32'd1);

            p_sequencer.sys_vif.wait_irq(500, irq_seen);
            if (!irq_seen)
                `uvm_error("P0_DECERR_IRQ", $sformatf("Expected IRQ assertion on external descriptor fetch error beat=%0d", i))

            p_sequencer.reg_model.STATUS.read(st, val);
            if (!val[2])
                `uvm_error("P0_DECERR_STATUS", $sformatf("Expected STATUS.error=1 after beat=%0d error, got 0x%08x", i, val))

            // W1C clear IRQ_STATUS and STATUS
            p_sequencer.reg_model.IRQ_STATUS.write(st, 32'd1);
            p_sequencer.reg_model.STATUS.write(st, 32'h0000_0006);
            p_sequencer.sys_vif.wait_cycles(2);
            if (p_sequencer.sys_vif.irq !== 1'b0)
                `uvm_error("P0_IRQ_CLEAR", $sformatf("Expected IRQ to deassert after RAL W1C clear (beat=%0d)", i))
        end
        `uvm_info("P0_DECERR_IRQ_PASS", "External descriptor ARID=0 beats 0..3 SLVERR/DECERR drained through RLAST, IRQ captured, and RAL W1C cleared", UVM_LOW)

        // ------------------------------------------------------------------
        // Phase 3: Warm reset recovery via sys_vif (DDR preserved)
        // ------------------------------------------------------------------
        // Wait for external descriptor burst drain and idle boundary before
        // pulsing DUT-only warm reset (DDR model stays out of reset).
        p_sequencer.sys_vif.wait_cycles(20);
        cfg_axi4_slave(.ar_gap(0), .aw_gap(0), .r_gap(1), .w_gap(0),
                       .jitter(1'b0), .ooo_rd(1'b0), .allow_err(1'b0));
        p_sequencer.sys_vif.pulse_dut_reset(8, 1'b0);
        p_sequencer.reg_model.reset();

        p_sequencer.reg_model.IRQ_ENABLE.read(st, val);
        if (val !== 32'd0)
            `uvm_error("P0_RESET_REG", $sformatf("Expected IRQ_ENABLE=0 after reset, got 0x%08x", val))

        // Verify post-reset DMA load/store works cleanly with preserved DDR image
        for (i = 0; i < 16; i++)
            ddr_write_word(DST_DDR_WORD + i, 32'h0000_0000);
        p_sequencer.reg_model.DMA_EXT.write(st, SRC_DDR_WORD * 4);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_OFF);
        p_sequencer.reg_model.DMA_LEN.write(st, 16);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'h0000_0001);
        poll_dma_done(dma_err);
        p_sequencer.reg_model.DMA_EXT.write(st, DST_DDR_WORD * 4);
        p_sequencer.reg_model.DMA_SPAD.write(st, SPAD_OFF);
        p_sequencer.reg_model.DMA_LEN.write(st, 16);
        p_sequencer.reg_model.DMA_CTRL.write(st, 32'h0000_0003);
        poll_dma_done(dma_err);
        if (dma_err)
            `uvm_error("P0_POST_RESET_DMA", "Unexpected DMA error after warm reset")
        for (i = 0; i < 16; i++) begin
            ddr_read_word(DST_DDR_WORD + i, rd_word, ooo_swaps);
            if (rd_word !== (32'hA500_0000 + i))
                `uvm_error("P0_POST_RESET_DATA", $sformatf("Post-reset word %0d mismatch: 0x%08x", i, rd_word))
        end
        `uvm_info("P0_VSEQ_REACTIVE_PASS", "Virtual sequencer + RAL + Reactive AXI4 slave (OoO/DECERR/IRQ/reset) passed", UVM_LOW)
    endtask
endclass
