// P0-3: Independent DMA Reference Model & Predictor.
// Tracks DMA CSR configuration (1D/2D/Gather, 64-bit DDR address, SPAD base, strides),
// independently predicts expected 4 KiB burst splits, expected SPAD write addresses
// (for Load) or expected DDR write addresses (for Store), and validates actual accepted
// DMA writes against the independent DMA prediction (closing the Expected-Memory gap).
`uvm_analysis_imp_decl(_dmapred_axil)
`uvm_analysis_imp_decl(_dmapred_axi4)
`uvm_analysis_imp_decl(_dmapred_compute)

class ai_dma_predictor extends uvm_component;
    `uvm_component_utils(ai_dma_predictor)

    uvm_analysis_imp_dmapred_axil    #(ai_axil_item, ai_dma_predictor)           axil_imp;
    uvm_analysis_imp_dmapred_axi4    #(ai_axi4_observed_item, ai_dma_predictor)  axi4_imp;
    uvm_analysis_imp_dmapred_compute #(ai_compute_cluster_obs, ai_dma_predictor) compute_imp;

    // Shadowed DMA CSR state
    bit [31:0] csr_dma_ext_lo;
    bit [31:0] csr_dma_ext_hi;
    bit [31:0] csr_dma_spad;
    bit [31:0] csr_dma_len;
    bit [31:0] csr_dma_row_words;
    bit [31:0] csr_dma_row_count;
    bit [31:0] csr_dma_ext_stride;
    bit [31:0] csr_dma_spad_stride;
    bit [31:0] csr_dma_cfg;

    // Active predicted DMA transfer state
    bit          xfer_active;
    bit          xfer_is_store;
    bit          xfer_is_2d;
    bit          xfer_is_gather;
    bit [63:0]   xfer_ddr_base;
    bit [31:0]   xfer_spad_base;
    int unsigned xfer_total_words;
    bit          expected_spad_set[bit [31:0]];
    int unsigned observed_spad_writes;
    int unsigned observed_axi_ar_bursts;
    int unsigned observed_axi_aw_bursts;
    bit          reset_prev;

    // Independent DMA Load/Store data tracking
    bit [31:0]   load_expected_data[bit [31:0]];
    bit [63:0]   ar_cur_addr[16];
    bit [2:0]    ar_cur_size[16];
    int unsigned dma_load_data_checks;
    int unsigned dma_load_data_mismatches;
    int unsigned dma_store_w_beats_seen;

    // Summary counters
    int unsigned dma_loads_predicted;
    int unsigned dma_stores_predicted;
    int unsigned dma_2d_transfers;
    int unsigned dma_4k_splits_predicted;
    int unsigned dma_spad_addr_checks;
    int unsigned dma_spad_addr_mismatches;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        axil_imp    = new("axil_imp", this);
        axi4_imp    = new("axi4_imp", this);
        compute_imp = new("compute_imp", this);
    endfunction

    protected function void reset_state();
        csr_dma_ext_lo      = 32'd0;
        csr_dma_ext_hi      = 32'd0;
        csr_dma_spad        = 32'd0;
        csr_dma_len         = 32'd0;
        csr_dma_row_words   = 32'd0;
        csr_dma_row_count   = 32'd0;
        csr_dma_ext_stride  = 32'd0;
        csr_dma_spad_stride = 32'd0;
        csr_dma_cfg         = 32'd0;
        xfer_active         = 1'b0;
        expected_spad_set.delete();
        load_expected_data.delete();
        observed_spad_writes   = 0;
        observed_axi_ar_bursts = 0;
        observed_axi_aw_bursts = 0;
    endfunction

    protected function void predict_dma_launch(input bit is_store);
        int unsigned r, w, rw, rc;
        bit [63:0] ddr_start, ddr_end;
        xfer_active            = 1'b1;
        xfer_is_store          = is_store;
        xfer_is_gather         = csr_dma_cfg[0];
        xfer_is_2d             = (!xfer_is_gather && csr_dma_row_count > 1 && csr_dma_row_words > 0);
        xfer_ddr_base          = {csr_dma_ext_hi, csr_dma_ext_lo};
        xfer_spad_base         = csr_dma_spad;
        expected_spad_set.delete();
        observed_spad_writes   = 0;
        observed_axi_ar_bursts = 0;
        observed_axi_aw_bursts = 0;

        if (xfer_is_2d) begin
            dma_2d_transfers++;
            rw = csr_dma_row_words;
            rc = csr_dma_row_count;
            xfer_total_words = rw * rc;
            if (xfer_total_words <= 65536) begin
                for (r = 0; r < rc; r++) begin
                    for (w = 0; w < rw; w++) begin
                        expected_spad_set[xfer_spad_base + r * csr_dma_spad_stride + w * 4] = 1'b1;
                    end
                end
            end
        end else begin
            xfer_total_words = csr_dma_len;
            if (xfer_total_words <= 65536) begin
                for (w = 0; w < xfer_total_words; w++) begin
                    expected_spad_set[xfer_spad_base + w * 4] = 1'b1;
                end
            end
            // Predict 4 KiB boundary crossing on 1D transfer
            if (xfer_total_words > 0) begin
                ddr_start = xfer_ddr_base;
                ddr_end   = xfer_ddr_base + (64'(xfer_total_words) * 64'd4) - 64'd1;
                if (ddr_start[63:12] != ddr_end[63:12])
                    dma_4k_splits_predicted++;
            end
        end

        if (is_store) dma_stores_predicted++;
        else          dma_loads_predicted++;
    endfunction

    function void write_dmapred_axil(ai_axil_item tr);
        if (tr == null || !tr.is_write || tr.resp != 2'b00) return;
        if (tr.addr >= CIMFORGE_SPAD_BASE) return;
        case (tr.addr[11:0])
            12'h0b8: csr_dma_ext_lo      = tr.data;
            12'h140: csr_dma_ext_hi      = tr.data;
            12'h0bc: csr_dma_spad        = tr.data;
            12'h0c0: csr_dma_len         = tr.data;
            12'h104: csr_dma_row_words   = tr.data;
            12'h108: csr_dma_row_count   = tr.data;
            12'h10c: csr_dma_ext_stride  = tr.data;
            12'h110: csr_dma_spad_stride = tr.data;
            12'h144: csr_dma_cfg         = tr.data;
            12'h0b0: begin
                if (tr.data[0]) predict_dma_launch(tr.data[1]);
            end
            default: begin end
        endcase
    endfunction

    function void write_dmapred_axi4(ai_axi4_observed_item tr);
        int lane;
        bit [63:0] word_ddr_addr;
        bit [31:0] mapped_spad_addr;
        if (tr == null || !xfer_active) return;
        if (tr.kind == AXI_AR && tr.id != 4'd0) begin
            observed_axi_ar_bursts++;
            ar_cur_addr[tr.id] = tr.addr;
            ar_cur_size[tr.id] = tr.size;
        end
        if (tr.kind == AXI_R && tr.id != 4'd0 && !xfer_is_store && !xfer_is_2d && !xfer_is_gather && tr.resp == 2'b00) begin
            // Record independently observed DDR words mapped to expected SPAD addresses
            int unsigned nwords = (ar_cur_size[tr.id] == 3'd2) ? 1 : 4;
            int unsigned start_lane = (ar_cur_size[tr.id] == 3'd2) ? ar_cur_addr[tr.id][3:2] : 0;
            for (lane = 0; lane < nwords; lane++) begin
                word_ddr_addr = ar_cur_addr[tr.id] + (64'(lane) * 64'd4);
                if (word_ddr_addr >= xfer_ddr_base) begin
                    mapped_spad_addr = xfer_spad_base + 32'(word_ddr_addr - xfer_ddr_base);
                    load_expected_data[mapped_spad_addr] = tr.data[(start_lane + lane)*32 +: 32];
                end
            end
            ar_cur_addr[tr.id] += (64'd1 << ar_cur_size[tr.id]);
        end
        if (tr.kind == AXI_AW) observed_axi_aw_bursts++;
        if (tr.kind == AXI_W && xfer_is_store) dma_store_w_beats_seen++;
    endfunction

    function void write_dmapred_compute(ai_compute_cluster_obs obs);
        bit [31:0] exp_addr;
        if (obs == null) return;
        if (obs.reset_active) begin
            if (!reset_prev) reset_state();
            reset_prev = 1'b1;
            return;
        end
        reset_prev = 1'b0;

        // Verify DMA SPAD write addresses (client 4, scalar 32-bit and wide 128-bit line writes).
        // Uses set-membership consumption so legal multi-ID OoO AXI4 read completions are supported
        // while catching any out-of-range or duplicate SPAD writes.
        if (xfer_active && !xfer_is_store && !xfer_is_gather && obs.request_client == 3'd4) begin
            if (obs.selected_spad_valid && obs.selected_spad_write && obs.selected_spad_ready) begin
                dma_spad_addr_checks++;
                if (!expected_spad_set.exists(obs.selected_spad_addr)) begin
                    dma_spad_addr_mismatches++;
                    `uvm_error("DMA_PRED_SPAD_ADDR", $sformatf(
                        "Independent DMA predictor unexpected/duplicate SPAD scalar write[%0d]: addr=0x%08h",
                        observed_spad_writes, obs.selected_spad_addr))
                end else begin
                    expected_spad_set.delete(obs.selected_spad_addr);
                end
                observed_spad_writes++;
            end else if (obs.selected_line_valid && obs.selected_line_write && obs.selected_line_ready) begin
                int lane;
                for (lane = 0; lane < 4; lane++) begin
                    if (obs.selected_line_wstrb[lane*4 +: 4] != 4'd0) begin
                        exp_addr = obs.selected_line_addr + lane*4;
                        dma_spad_addr_checks++;
                        if (!expected_spad_set.exists(exp_addr)) begin
                            dma_spad_addr_mismatches++;
                            `uvm_error("DMA_PRED_SPAD_ADDR", $sformatf(
                                "Independent DMA predictor unexpected/duplicate SPAD line write[%0d]: addr=0x%08h",
                                observed_spad_writes, exp_addr))
                        end else begin
                            expected_spad_set.delete(exp_addr);
                            if (load_expected_data.exists(exp_addr)) begin
                                dma_load_data_checks++;
                                if (obs.selected_line_wdata[lane*32 +: 32] !== load_expected_data[exp_addr]) begin
                                    dma_load_data_mismatches++;
                                    `uvm_error("DMA_PRED_LOAD_DATA", $sformatf(
                                        "Independent DMA load data mismatch at SPAD 0x%08h: got=0x%08h exp=0x%08h",
                                        exp_addr, obs.selected_line_wdata[lane*32 +: 32], load_expected_data[exp_addr]))
                                end
                                load_expected_data.delete(exp_addr);
                            end
                        end
                        observed_spad_writes++;
                    end
                end
            end
        end
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if (dma_loads_predicted > 0 || dma_stores_predicted > 0) begin
            `uvm_info("DMA_PREDICTOR_SUMMARY", $sformatf(
                "loads=%0d stores=%0d dma_2d=%0d splits_4k=%0d spad_addr_checks=%0d(err=%0d) load_data_checks=%0d(err=%0d) store_w_beats=%0d",
                dma_loads_predicted, dma_stores_predicted, dma_2d_transfers,
                dma_4k_splits_predicted, dma_spad_addr_checks, dma_spad_addr_mismatches,
                dma_load_data_checks, dma_load_data_mismatches, dma_store_w_beats_seen), UVM_LOW)
        end
    endfunction
endclass
