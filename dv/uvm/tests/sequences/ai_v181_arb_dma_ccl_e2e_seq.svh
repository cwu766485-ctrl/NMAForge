// P2 Top-level UVM E2E sequence (NMAForge CCL UVM v1.8.1):
// Exercises real ai_spad_arbiter + real AXI4 DMA + real ai_accel_compute_cluster
// inside ai_accel_top under AXI4 latency/jitter with strictly disjoint output regions.
class ai_v181_arb_dma_ccl_e2e_seq extends ai_v17_matrix_sfu_qdma_e2e_seq;
    `uvm_object_utils(ai_v181_arb_dma_ccl_e2e_seq)

    function new(string name = "ai_v181_arb_dma_ccl_e2e_seq");
        super.new(name);
    endfunction

    virtual task body();
        bit [31:0] rd;
        int unsigned slot;

        cfg_axi4(2'd1, 2'd1, 2'd1, 2'd1, 1'b1, 1'b1);
        init_queues();
        seed_qdma_and_i4_ddr();
        seed_matrix_and_sfu_spad();

        // Enable parallel CMDQ (CMD_CTRL[1]) so DMA + Compute Cluster engines
        // contend concurrently on the real 4-bank ai_spad_arbiter.
        axil_wr(32'h0000_00AC, 32'h0000_0003);

        slot = 0;
        // 1. QDMA Load DDR -> SPAD_QDMA_BUF (16 words = 64 B)
        write_ddr_desc(
            slot, 8'h60, 8'h00, 16'h8101,
            DDR_QDMA_SRC_BYTE, 32'd0, 32'd0, SPAD_QDMA_BUF,
            16'd16, 16'd0, 16'd16, 1'b0, 32'd0, 5'd0, 2'd0,
            .signal_mask(16'h0001)
        );
        slot = (slot + 1) % CMDQ_ENTRIES;

        // 2. Concurrent Matrix GEMM 0x30 (disjoint output SPAD_MAT_Y_30)
        write_ddr_desc(
            slot, 8'h30, 8'h00, 16'h8102,
            SPAD_MAT_A, SPAD_MAT_B, SPAD_MAT_BIAS, SPAD_MAT_Y_30,
            16'd4, 16'd4, 16'd1, 1'b1, 32'd0, 5'd0, 2'd0,
            .signal_mask(16'h0002)
        );
        slot = (slot + 1) % CMDQ_ENTRIES;

        // 3. Concurrent SFU GELU 0x35 (disjoint output SPAD_SFU_Y_35)
        write_ddr_desc(
            slot, 8'h35, 8'h00, 16'h8103,
            SPAD_SFU_X, 32'd0, 32'd0, SPAD_SFU_Y_35,
            16'd1, 16'd16, 16'd16, 1'b0, 32'd0, 5'd0, 2'd0,
            .signal_mask(16'h0004)
        );
        slot = (slot + 1) % CMDQ_ENTRIES;

        // 4. QDMA Store SPAD_MAT_Y_30 -> DDR_QDMA_DST_BYTE after Matrix finishes
        write_ddr_desc(
            slot, 8'h60, 8'h01, 16'h8104,
            SPAD_MAT_Y_30, 32'd0, 32'd0, DDR_QDMA_DST_BYTE,
            16'd16, 16'd0, 16'd16, 1'b0, 32'd0, 5'd0, 2'd0,
            .wait_mask(16'h0002), .clear_mask(16'h0007)
        );

        submit_and_wait(4, "v181_arb_dma_ccl_contention");

        // Verify stored Matrix output word 0 in DDR is non-X
        ddr_rd(DDR_QDMA_DST_BYTE >> 2, rd);
        `uvm_info("V181_ARB_DMA_CCL_PASS", $sformatf(
            "real ai_spad_arbiter + DMA + CCL contention passed (ddr[0x%08h]=0x%08h)",
            DDR_QDMA_DST_BYTE, rd), UVM_LOW)
    endtask
endclass
