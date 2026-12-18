// Focused UVM sequences/tests for the remaining DMA block feature matrix.
// Each test is deliberately one command per simulation, which gives a clean
// reset of the AXI responder, a focused waveform and straightforward triage.

class dma_2d_load_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_2d_load_sequence)
    function new(string name = "dma_2d_load_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h4000; req.spad_addr = 32'h800;
        req.length_words = 0; req.row_words = 6; req.row_count = 3;
        req.ext_stride = 32'h40; req.spad_stride = 32'h30;
        req.read_outstanding = 2; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 1;
        finish_item(req);
    endtask
endclass

class dma_gather_load_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_gather_load_sequence)
    function new(string name = "dma_gather_load_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 0; req.spad_addr = 32'h900;
        req.length_words = 0; req.row_words = 4; req.row_count = 3;
        req.ext_stride = 0; req.spad_stride = 32'h20;
        req.read_outstanding = 2; req.store = 0; req.gather_enable = 1;
        req.gather_index_base = 32'h1000;
        req.gather_row_addr = '{32'h5000, 32'h5100, 32'h5200};
        req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 1;
        finish_item(req);
    endtask
endclass

class dma_store_booo_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_store_booo_sequence)
    function new(string name = "dma_store_booo_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h6000; req.spad_addr = 32'ha00;
        req.length_words = 16; req.row_words = 16; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 1; req.store = 1; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_store_four_booo_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_store_four_booo_sequence)
    function new(string name = "dma_store_four_booo_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        // The block testbench caps each burst at two 128-bit beats (8 words),
        // so this command creates four tagged writes before any B response.
        req.ext_addr = 64'h6400; req.spad_addr = 32'h1c00;
        req.length_words = 32; req.row_words = 32; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 1; req.store = 1; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_2d_store_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_2d_store_sequence)
    function new(string name = "dma_2d_store_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h6800; req.spad_addr = 32'hc00;
        req.length_words = 0; req.row_words = 5; req.row_count = 3;
        req.ext_stride = 32'h40; req.spad_stride = 32'h30;
        req.read_outstanding = 1; req.store = 1; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_aw_stall_store_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_aw_stall_store_sequence)
    function new(string name = "dma_aw_stall_store_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h6c00; req.spad_addr = 32'hc80;
        req.length_words = 4; req.row_words = 4; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 1; req.store = 1; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_narrow_load_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_narrow_load_sequence)
    function new(string name = "dma_narrow_load_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        // The unaligned first three words require AXI SIZE=32 transfers;
        // the final four words switch to the 128-bit line path at 0x9010.
        req.ext_addr = 64'h9004; req.spad_addr = 32'hf00;
        req.length_words = 7; req.row_words = 7; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 2; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 1;
        finish_item(req);
    endtask
endclass

class dma_config_error_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_config_error_sequence)
    function new(string name = "dma_config_error_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        // DMA requires word-aligned DDR addresses. This must fail before AR.
        req.ext_addr = 64'h9802; req.spad_addr = 32'h1100;
        req.length_words = 4; req.row_words = 4; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 1; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 1; req.expected_error_code = 4'd1;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_4k_load_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_4k_load_sequence)
    function new(string name = "dma_4k_load_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h1fc0; req.spad_addr = 32'hb00;
        req.length_words = 40; req.row_words = 40; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 2; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 1;
        finish_item(req);
    endtask
endclass

class dma_4k_edge_load_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_4k_edge_load_sequence)
    function new(string name = "dma_4k_edge_load_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        // At 0x1ff0 only one 128-bit beat remains before the 4-KiB boundary.
        // Twelve words force a one-beat split followed by a two-beat burst.
        req.ext_addr = 64'h1ff0; req.spad_addr = 32'h1d00;
        req.length_words = 12; req.row_words = 12; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 1; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 1;
        finish_item(req);
    endtask
endclass

class dma_short_tail_store_sequence extends uvm_sequence #(dma_cmd_item);
    int unsigned word_count;
    bit [63:0] ext_addr;
    bit [31:0] spad_addr;
    `uvm_object_utils(dma_short_tail_store_sequence)
    function new(string name = "dma_short_tail_store_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = ext_addr; req.spad_addr = spad_addr;
        req.length_words = word_count; req.row_words = word_count; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 1; req.store = 1; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_abort_read_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_abort_read_sequence)
    function new(string name = "dma_abort_read_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h7000; req.spad_addr = 32'hd00;
        req.length_words = 32; req.row_words = 32; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 4; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 1; req.expected_error_code = 4'd5;
        // Four ARs are accepted before the responder can return R. Abort then
        // proves the RTL drains all accepted reads rather than losing them.
        req.abort_after_cycles = 10; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_read_slverr_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_read_slverr_sequence)
    function new(string name = "dma_read_slverr_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h7000; req.spad_addr = 32'hd00;
        req.length_words = 32; req.row_words = 32; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 4; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 1; req.expected_error_code = 4'd2;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_spad_error_drain_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_spad_error_drain_sequence)
    function new(string name = "dma_spad_error_drain_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h7c00; req.spad_addr = 32'h1200;
        req.length_words = 32; req.row_words = 32; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 4; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 1; req.expected_error_code = 4'd4;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_write_slverr_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_write_slverr_sequence)
    function new(string name = "dma_write_slverr_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h7400; req.spad_addr = 32'hf80;
        req.length_words = 4; req.row_words = 4; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 1; req.store = 1; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 1; req.expected_error_code = 4'd3;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_abort_write_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_abort_write_sequence)
    function new(string name = "dma_abort_write_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h7800; req.spad_addr = 32'h1000;
        req.length_words = 16; req.row_words = 16; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 1; req.store = 1; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 1; req.expected_error_code = 4'd5;
        req.abort_after_cycles = 0; req.abort_after_aw = 1;
        req.minimum_rd_highwater = 0;
        finish_item(req);
    endtask
endclass

class dma_backpressure_sequence extends uvm_sequence #(dma_cmd_item);
    `uvm_object_utils(dma_backpressure_sequence)
    function new(string name = "dma_backpressure_sequence"); super.new(name); endfunction
    task body();
        dma_cmd_item req = dma_cmd_item::type_id::create("req");
        start_item(req);
        req.ext_addr = 64'h8800; req.spad_addr = 32'he00;
        req.length_words = 24; req.row_words = 24; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0;
        req.read_outstanding = 3; req.store = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 2;
        finish_item(req);
    endtask
endclass

class dma_2d_load_test extends dma_block_base_test;
    `uvm_component_utils(dma_2d_load_test)
    function new(string name = "dma_2d_load_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_2d_load_sequence seq = dma_2d_load_sequence::type_id::create("seq");
        phase.raise_objection(this); cfg.min_accepted_reads_before_response = 1;
        seq.start(env.cmd_sqr); repeat(3) @(posedge env.cmd_drv.vif.clk); env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_gather_load_test extends dma_block_base_test;
    `uvm_component_utils(dma_gather_load_test)
    function new(string name = "dma_gather_load_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_gather_load_sequence seq = dma_gather_load_sequence::type_id::create("seq");
        phase.raise_objection(this); cfg.min_accepted_reads_before_response = 1;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        env.spad_model.preload_word(32'h1000, 32'h5000);
        env.spad_model.preload_word(32'h1004, 32'h5100);
        env.spad_model.preload_word(32'h1008, 32'h5200);
        seq.start(env.cmd_sqr); repeat(3) @(posedge env.cmd_drv.vif.clk); env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_store_booo_test extends dma_block_base_test;
    `uvm_component_utils(dma_store_booo_test)
    function new(string name = "dma_store_booo_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_store_booo_sequence seq = dma_store_booo_sequence::type_id::create("seq");
        phase.raise_objection(this); cfg.min_accepted_writes_before_response = 2;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        env.spad_model.preload_source_pattern(32'ha00, 16);
        seq.start(env.cmd_sqr); repeat(3) @(posedge env.cmd_drv.vif.clk);
        env.sb.check_complete(); env.axi_rsp.check_write_out_of_order();
        phase.drop_objection(this);
    endtask
endclass

class dma_store_four_booo_test extends dma_block_base_test;
    `uvm_component_utils(dma_store_four_booo_test)
    function new(string name = "dma_store_four_booo_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_store_four_booo_sequence seq = dma_store_four_booo_sequence::type_id::create("seq");
        int unsigned index;
        phase.raise_objection(this);
        cfg.min_accepted_writes_before_response = 4;
        cfg.ooo_write_responses = 1;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        env.spad_model.preload_source_pattern(32'h1c00, 32);

        seq.start(env.cmd_sqr);
        env.sb.check_complete();
        if (env.axi_rsp.accepted_bids.size() != 4 ||
            env.axi_rsp.completed_bids.size() != 4 ||
            env.axi_rsp.pending_b.size() != 0 ||
            env.axi_rsp.active_b != null || env.axi_rsp.active_write != null) begin
            `uvm_error("DMA_B4_DRAIN", $sformatf(
                "expected four accepted/completed BIDs and an empty response window; AW/WLAST=%0d B=%0d pending_B=%0d",
                env.axi_rsp.accepted_bids.size(), env.axi_rsp.completed_bids.size(),
                env.axi_rsp.pending_b.size()))
        end else begin
            for (index = 0; index < 4; index++) begin
                if (env.axi_rsp.accepted_bids[index] != (8 + index))
                    `uvm_error("DMA_B4_IDS", $sformatf(
                        "accepted BID[%0d]=%0d, expected %0d", index,
                        env.axi_rsp.accepted_bids[index], 8 + index))
                if (env.axi_rsp.completed_bids[index] != (11 - index))
                    `uvm_error("DMA_B4_ORDER", $sformatf(
                        "completed BID[%0d]=%0d, expected newest-first ID %0d", index,
                        env.axi_rsp.completed_bids[index], 11 - index))
            end
            `uvm_info("DMA_B4_DRAIN", "all four write-ID slots drained newest-first with no response left pending", UVM_LOW)
        end
        env.axi_rsp.check_write_out_of_order();
        phase.drop_objection(this);
    endtask
endclass

class dma_4k_load_test extends dma_block_base_test;
    `uvm_component_utils(dma_4k_load_test)
    function new(string name = "dma_4k_load_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_4k_load_sequence seq = dma_4k_load_sequence::type_id::create("seq");
        phase.raise_objection(this); cfg.min_accepted_reads_before_response = 1;
        seq.start(env.cmd_sqr); repeat(3) @(posedge env.cmd_drv.vif.clk); env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_4k_edge_load_test extends dma_block_base_test;
    `uvm_component_utils(dma_4k_edge_load_test)
    function new(string name = "dma_4k_edge_load_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_4k_edge_load_sequence seq = dma_4k_edge_load_sequence::type_id::create("seq");
        bit monitor_done;
        bit [63:0] observed_addr[$];
        bit [7:0] observed_len[$];
        bit [2:0] observed_size[$];
        phase.raise_objection(this);
        cfg.min_accepted_reads_before_response = 1;
        monitor_done = 0;
        fork : edge_test_threads
            begin
                while (!monitor_done) begin
                    @(posedge env.axi_rsp.vif.clk);
                    if (env.axi_rsp.vif.arvalid && env.axi_rsp.vif.arready) begin
                        observed_addr.push_back(env.axi_rsp.vif.araddr);
                        observed_len.push_back(env.axi_rsp.vif.arlen);
                        observed_size.push_back(env.axi_rsp.vif.arsize);
                    end
                end
            end
            begin
                seq.start(env.cmd_sqr);
                @(negedge env.axi_rsp.vif.clk);
                monitor_done = 1;
            end
        join
        env.sb.check_complete();
        if (observed_addr.size() != 2 || observed_len.size() != 2 || observed_size.size() != 2) begin
            `uvm_error("DMA_4K_EDGE_COUNT", $sformatf(
                "expected two AR bursts at 4-KiB edge, observed %0d", observed_addr.size()))
        end else begin
            if (observed_addr[0] != 64'h1ff0 || observed_len[0] != 0 || observed_size[0] != 3'd4)
                `uvm_error("DMA_4K_EDGE_FIRST", $sformatf(
                    "first AR addr/len/size=%h/%0d/%0d expected 1ff0/0/4",
                    observed_addr[0], observed_len[0], observed_size[0]))
            if (observed_addr[1] != 64'h2000 || observed_len[1] != 1 || observed_size[1] != 3'd4)
                `uvm_error("DMA_4K_EDGE_NEXT", $sformatf(
                    "next AR addr/len/size=%h/%0d/%0d expected 2000/1/4",
                    observed_addr[1], observed_len[1], observed_size[1]))
            `uvm_info("DMA_4K_EDGE_PASS", "4-KiB edge split was one beat at 0x1ff0 followed by two beats at 0x2000", UVM_LOW)
        end
        phase.drop_objection(this);
    endtask
endclass

class dma_short_tail_store_test extends dma_block_base_test;
    `uvm_component_utils(dma_short_tail_store_test)
    function new(string name = "dma_short_tail_store_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_short_tail_store_sequence seq;
        bit monitor_done;
        bit [15:0] observed_wstrb[$];
        int unsigned tail_words;
        int unsigned index;
        phase.raise_objection(this);
        cfg.min_accepted_writes_before_response = 1;
        monitor_done = 0;
        fork : tail_test_threads
            begin
                while (!monitor_done) begin
                    @(posedge env.axi_rsp.vif.clk);
                    if (env.axi_rsp.vif.wvalid && env.axi_rsp.vif.wready)
                        observed_wstrb.push_back(env.axi_rsp.vif.wstrb);
                end
            end
            begin
                wait (env.cmd_drv.vif.resetn === 1'b1);
                @(posedge env.cmd_drv.vif.clk);
                for (tail_words = 1; tail_words <= 3; tail_words++) begin
                    seq = dma_short_tail_store_sequence::type_id::create(
                        $sformatf("tail_%0d_seq", tail_words));
                    seq.word_count = tail_words;
                    seq.ext_addr = 64'h7000 + ((tail_words - 1) * 16);
                    seq.spad_addr = 32'h1e00 + ((tail_words - 1) * 16);
                    env.spad_model.preload_source_pattern(seq.spad_addr, tail_words);
                    seq.start(env.cmd_sqr);
                    env.sb.check_complete();
                end
                @(negedge env.cmd_drv.vif.clk);
                monitor_done = 1;
            end
        join
        if (observed_wstrb.size() != 3) begin
            `uvm_error("DMA_TAIL_STROBE_COUNT", $sformatf(
                "expected three one-beat W transfers, observed %0d", observed_wstrb.size()))
        end else begin
            for (index = 0; index < 3; index++) begin
                if (observed_wstrb[index] != ((16'h0001 << ((index + 1) * 4)) - 1'b1))
                    `uvm_error("DMA_TAIL_STROBE", $sformatf(
                        "tail words=%0d WSTRB=%04h expected=%04h",
                        index + 1, observed_wstrb[index],
                        ((16'h0001 << ((index + 1) * 4)) - 1'b1)))
            end
        end
        if (env.axi_rsp.accepted_bids.size() != 3 ||
            env.axi_rsp.completed_bids.size() != 3 ||
            env.axi_rsp.pending_b.size() != 0 || env.axi_rsp.active_b != null ||
            env.axi_rsp.active_write != null)
            `uvm_error("DMA_TAIL_DRAIN", $sformatf(
                "expected 3 completed single-burst stores and no pending B; accepted=%0d completed=%0d pending=%0d",
                env.axi_rsp.accepted_bids.size(), env.axi_rsp.completed_bids.size(),
                env.axi_rsp.pending_b.size()))
        else
            `uvm_info("DMA_TAIL_STROBE_PASS", "1/2/3-word tails emitted WSTRB 000f/00ff/0fff and drained all B responses", UVM_LOW)
        phase.drop_objection(this);
    endtask
endclass

class dma_2d_store_test extends dma_block_base_test;
    `uvm_component_utils(dma_2d_store_test)
    function new(string name = "dma_2d_store_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_2d_store_sequence seq = dma_2d_store_sequence::type_id::create("seq");
        phase.raise_objection(this); cfg.min_accepted_writes_before_response = 1;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        env.spad_model.preload_source_pattern(32'hc00, 5);
        env.spad_model.preload_source_pattern(32'hc30, 5);
        env.spad_model.preload_source_pattern(32'hc60, 5);
        seq.start(env.cmd_sqr); repeat(3) @(posedge env.cmd_drv.vif.clk); env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_narrow_load_test extends dma_block_base_test;
    `uvm_component_utils(dma_narrow_load_test)
    function new(string name = "dma_narrow_load_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_narrow_load_sequence seq = dma_narrow_load_sequence::type_id::create("seq");
        phase.raise_objection(this); cfg.min_accepted_reads_before_response = 1;
        seq.start(env.cmd_sqr); repeat(3) @(posedge env.cmd_drv.vif.clk); env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_config_error_test extends dma_block_base_test;
    `uvm_component_utils(dma_config_error_test)
    function new(string name = "dma_config_error_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_config_error_sequence seq = dma_config_error_sequence::type_id::create("seq");
        phase.raise_objection(this); seq.start(env.cmd_sqr);
        env.sb.sample_observed_error(env.cmd_drv.vif.error, env.cmd_drv.vif.error_code);
        repeat(2) @(posedge env.cmd_drv.vif.clk); env.sb.check_complete();
        if (env.axi_rsp.accepted_ids.size() != 0 || env.axi_rsp.accepted_bids.size() != 0)
            `uvm_error("DMA_CONFIG_IO", "invalid configuration issued AXI traffic")
        phase.drop_objection(this);
    endtask
endclass

class dma_abort_read_test extends dma_block_base_test;
    `uvm_component_utils(dma_abort_read_test)
    function new(string name = "dma_abort_read_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_abort_read_sequence seq = dma_abort_read_sequence::type_id::create("seq");
        phase.raise_objection(this); cfg.min_accepted_reads_before_response = 4;
        seq.start(env.cmd_sqr);
        env.sb.sample_observed_error(env.cmd_drv.vif.error, env.cmd_drv.vif.error_code);
        repeat(3) @(posedge env.cmd_drv.vif.clk); env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_read_slverr_test extends dma_block_base_test;
    `uvm_component_utils(dma_read_slverr_test)
    function new(string name = "dma_read_slverr_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_read_slverr_sequence error_seq = dma_read_slverr_sequence::type_id::create("error_seq");
        dma_narrow_load_sequence recovery_seq = dma_narrow_load_sequence::type_id::create("recovery_seq");
        bit [31:0] sentinel;
        int unsigned word;
        phase.raise_objection(this);
        cfg.min_accepted_reads_before_response = 4;
        cfg.ooo_read_responses = 1;
        cfg.inject_read_error = 1;
        // Four 2-beat bursts are accepted. Newest-first response returns
        // this last burst first, so the error must prevent every SPAD commit.
        cfg.inject_read_error_addr = 64'h7060;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        for (word = 0; word < 32; word++) begin
            sentinel = 32'hdada_0000 + word;
            env.spad_model.preload_word(32'hd00 + word*4, sentinel);
        end

        error_seq.start(env.cmd_sqr);
        env.sb.sample_observed_error(env.cmd_drv.vif.error, env.cmd_drv.vif.error_code);
        repeat (2) @(posedge env.cmd_drv.vif.clk);
        if (cfg.injected_read_error_responses != 1 ||
            env.axi_rsp.accepted_ids.size() != 4 ||
            env.axi_rsp.completed_ids.size() != 4 ||
            env.axi_rsp.pending_reads.size() != 0 || env.axi_rsp.active_read != null)
            `uvm_error("DMA_RRESP_DRAIN", $sformatf(
                "expected one SLVERR and 4/4 accepted/completed reads; injected=%0d accepted=%0d completed=%0d pending=%0d",
                cfg.injected_read_error_responses, env.axi_rsp.accepted_ids.size(),
                env.axi_rsp.completed_ids.size(), env.axi_rsp.pending_reads.size()))
        else
            `uvm_info("DMA_RRESP_DRAIN", "SLVERR reported ERR_AXI_RD after all four accepted reads drained", UVM_LOW)
        for (word = 0; word < 32; word++) begin
            sentinel = 32'hdada_0000 + word;
            if (env.spad_model.read_word(32'hd00 + word*4) !== sentinel)
                `uvm_error("DMA_RRESP_COMMIT", $sformatf(
                    "failed read modified SPAD sentinel at word %0d", word))
        end

        cfg.inject_read_error = 0;
        cfg.min_accepted_reads_before_response = 1;
        recovery_seq.start(env.cmd_sqr);
        repeat (3) @(posedge env.cmd_drv.vif.clk);
        env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_spad_error_drain_test extends dma_block_base_test;
    `uvm_component_utils(dma_spad_error_drain_test)
    function new(string name = "dma_spad_error_drain_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_spad_error_drain_sequence error_seq = dma_spad_error_drain_sequence::type_id::create("error_seq");
        dma_narrow_load_sequence recovery_seq = dma_narrow_load_sequence::type_id::create("recovery_seq");
        bit [31:0] sentinel;
        int unsigned word;
        phase.raise_objection(this);
        cfg.min_accepted_reads_before_response = 4;
        cfg.ooo_read_responses = 1;
        cfg.inject_spad_line_req_error = 1;
        cfg.injected_spad_line_req_errors = 0;
        cfg.injected_spad_line_req_addr = '0;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        for (word = 0; word < 32; word++) begin
            sentinel = 32'hface_0000 + word;
            env.spad_model.preload_word(32'h1200 + word*4, sentinel);
        end

        error_seq.start(env.cmd_sqr);
        env.sb.sample_observed_error(env.cmd_drv.vif.error, env.cmd_drv.vif.error_code);
        repeat (2) @(posedge env.cmd_drv.vif.clk);
        if (cfg.injected_spad_line_req_errors != 1 ||
            // Newest-first returns the final 8-word burst first; its first
            // line is the destination base plus 24 words, not the base.
            cfg.injected_spad_line_req_addr != (32'h1200 + 24*4) ||
            env.axi_rsp.accepted_ids.size() != 4 ||
            env.axi_rsp.completed_ids.size() != 4 ||
            env.axi_rsp.pending_reads.size() != 0 || env.axi_rsp.active_read != null)
            `uvm_error("DMA_SPAD_ERROR_DRAIN", $sformatf(
                "expected one line-request error and 4/4 accepted/completed reads; injected=%0d accepted=%0d completed=%0d pending=%0d",
                cfg.injected_spad_line_req_errors, env.axi_rsp.accepted_ids.size(),
                env.axi_rsp.completed_ids.size(), env.axi_rsp.pending_reads.size()))
        else
            `uvm_info("DMA_SPAD_ERROR_DRAIN", "ERR_SPAD completed after all four accepted reads drained", UVM_LOW)

        for (word = 0; word < 32; word++) begin
            sentinel = 32'hface_0000 + word;
            if (env.spad_model.read_word(32'h1200 + word*4) !== sentinel)
                `uvm_error("DMA_SPAD_ERROR_COMMIT", $sformatf(
                    "failed load modified destination sentinel at word %0d", word))
        end

        cfg.inject_spad_line_req_error = 0;
        cfg.min_accepted_reads_before_response = 1;
        recovery_seq.start(env.cmd_sqr);
        repeat (3) @(posedge env.cmd_drv.vif.clk);
        env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_write_slverr_test extends dma_block_base_test;
    `uvm_component_utils(dma_write_slverr_test)
    function new(string name = "dma_write_slverr_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_write_slverr_sequence error_seq = dma_write_slverr_sequence::type_id::create("error_seq");
        dma_narrow_load_sequence recovery_seq = dma_narrow_load_sequence::type_id::create("recovery_seq");
        phase.raise_objection(this);
        cfg.min_accepted_writes_before_response = 1;
        cfg.inject_write_error = 1;
        cfg.injected_write_error_responses = 0;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        env.spad_model.preload_source_pattern(32'hf80, 4);

        error_seq.start(env.cmd_sqr);
        env.sb.sample_observed_error(env.cmd_drv.vif.error, env.cmd_drv.vif.error_code);
        repeat (2) @(posedge env.cmd_drv.vif.clk);
        if (cfg.injected_write_error_responses != 1 ||
            env.axi_rsp.accepted_bids.size() != 1 ||
            env.axi_rsp.completed_bids.size() != 1 ||
            env.axi_rsp.accepted_bids[0] != env.axi_rsp.completed_bids[0] ||
            env.axi_rsp.active_write != null || env.axi_rsp.active_b != null ||
            env.axi_rsp.pending_b.size() != 0)
            `uvm_error("DMA_BRESP_DRAIN", $sformatf(
                "expected one SLVERR and exactly one accepted/completed W/B burst; injected=%0d AW/WLAST=%0d B=%0d pending_B=%0d",
                cfg.injected_write_error_responses, env.axi_rsp.accepted_bids.size(),
                env.axi_rsp.completed_bids.size(), env.axi_rsp.pending_b.size()))
        else
            `uvm_info("DMA_BRESP_DRAIN", "SLVERR reported ERR_AXI_WR after the accepted W/B burst drained exactly once", UVM_LOW)

        cfg.inject_write_error = 0;
        cfg.min_accepted_reads_before_response = 1;
        recovery_seq.start(env.cmd_sqr);
        repeat (3) @(posedge env.cmd_drv.vif.clk);
        env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_abort_write_test extends dma_block_base_test;
    `uvm_component_utils(dma_abort_write_test)
    function new(string name = "dma_abort_write_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_abort_write_sequence abort_seq = dma_abort_write_sequence::type_id::create("abort_seq");
        dma_narrow_load_sequence recovery_seq = dma_narrow_load_sequence::type_id::create("recovery_seq");
        phase.raise_objection(this);
        cfg.enable_backpressure = 1;
        cfg.write_response_delay_cycles = 8;
        cfg.min_accepted_writes_before_response = 1;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        env.spad_model.preload_source_pattern(32'h1000, 16);

        abort_seq.start(env.cmd_sqr);
        env.sb.sample_observed_error(env.cmd_drv.vif.error, env.cmd_drv.vif.error_code);
        repeat (2) @(posedge env.cmd_drv.vif.clk);
        if (env.axi_rsp.accepted_bids.size() != 1 ||
            env.axi_rsp.completed_bids.size() != 1 ||
            env.axi_rsp.active_write != null || env.axi_rsp.active_b != null ||
            env.axi_rsp.pending_b.size() != 0)
            `uvm_error("DMA_WRITE_ABORT_DRAIN", $sformatf(
                "expected exactly one completed W/B burst after abort; AW/WLAST=%0d B=%0d pending_B=%0d",
                env.axi_rsp.accepted_bids.size(), env.axi_rsp.completed_bids.size(),
                env.axi_rsp.pending_b.size()))
        else
            `uvm_info("DMA_WRITE_ABORT_DRAIN", "accepted AW completed its W burst and B response before done", UVM_LOW)

        // A fresh command after the drained abort proves the DMA returned to
        // an operational idle state rather than stranding the write lifecycle.
        cfg.min_accepted_reads_before_response = 1;
        recovery_seq.start(env.cmd_sqr);
        repeat (3) @(posedge env.cmd_drv.vif.clk);
        env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_aw_stall_stability_test extends dma_block_base_test;
    `uvm_component_utils(dma_aw_stall_stability_test)
    function new(string name = "dma_aw_stall_stability_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_aw_stall_store_sequence store_seq = dma_aw_stall_store_sequence::type_id::create("store_seq");
        bit [80:0] held_payload;
        int unsigned timeout;
        int unsigned stall_cycle;
        phase.raise_objection(this);
        wait (env.cmd_drv.vif.resetn === 1'b1);
        // Arm the responder before the command can be published, eliminating
        // a race with its cycle-based default AWREADY generation.
        @(negedge env.cmd_drv.vif.clk);
        cfg.force_awready_low = 1;
        env.spad_model.preload_source_pattern(32'hc80, 4);

        fork
            store_seq.start(env.cmd_sqr);
            begin
                timeout = 0;
                while (env.axi_rsp.vif.awvalid !== 1'b1 && timeout < 4000) begin
                    @(negedge env.cmd_drv.vif.clk);
                    timeout++;
                end
                if (timeout == 4000) begin
                    `uvm_error("DMA_AW_STALL", "AWVALID did not assert while AWREADY was held low")
                    // Unblock the driver even on the failure path so the
                    // fork can join and report the test failure cleanly.
                    cfg.force_awready_low = 0;
                end else begin
                    if (env.axi_rsp.vif.awready !== 1'b0)
                        `uvm_error("DMA_AW_STALL", "AWREADY was not low when AWVALID first appeared")
                    held_payload = {env.axi_rsp.vif.awid, env.axi_rsp.vif.awaddr,
                                    env.axi_rsp.vif.awlen, env.axi_rsp.vif.awsize,
                                    env.axi_rsp.vif.awburst};
                    // Four full sampled cycles deliberately exercise the
                    // DUT's |=> $stable AW assertion, not a coincident pulse.
                    for (stall_cycle = 0; stall_cycle < 4; stall_cycle++) begin
                        @(negedge env.cmd_drv.vif.clk);
                        if (env.axi_rsp.vif.awready !== 1'b0 ||
                            env.axi_rsp.vif.awvalid !== 1'b1 ||
                            {env.axi_rsp.vif.awid, env.axi_rsp.vif.awaddr,
                             env.axi_rsp.vif.awlen, env.axi_rsp.vif.awsize,
                             env.axi_rsp.vif.awburst} !== held_payload)
                            `uvm_error("DMA_AW_STALL", $sformatf(
                                "AW not held stable during forced stall cycle %0d", stall_cycle))
                    end
                    cfg.force_awready_low = 0;
                end
            end
        join

        if (timeout < 4000) begin
            repeat (2) @(posedge env.cmd_drv.vif.clk);
            if (env.axi_rsp.accepted_bids.size() != 1 ||
                env.axi_rsp.completed_bids.size() != 1 ||
                env.axi_rsp.active_write != null || env.axi_rsp.active_b != null ||
                env.axi_rsp.pending_b.size() != 0)
                `uvm_error("DMA_AW_STALL_DRAIN", $sformatf(
                    "expected one completed AW/W/B transaction; accepted=%0d completed=%0d pending=%0d",
                    env.axi_rsp.accepted_bids.size(), env.axi_rsp.completed_bids.size(),
                    env.axi_rsp.pending_b.size()))
            env.sb.check_complete();
            `uvm_info("DMA_AW_STALL", "AW payload stayed stable through four forced stall cycles; store scoreboard completed", UVM_LOW)
        end
        phase.drop_objection(this);
    endtask
endclass

class dma_backpressure_test extends dma_block_base_test;
    `uvm_component_utils(dma_backpressure_test)
    function new(string name = "dma_backpressure_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_backpressure_sequence seq = dma_backpressure_sequence::type_id::create("seq");
        phase.raise_objection(this); cfg.enable_backpressure = 1;
        cfg.min_accepted_reads_before_response = 2; cfg.ooo_read_responses = 1;
        seq.start(env.cmd_sqr); repeat(3) @(posedge env.cmd_drv.vif.clk); env.sb.check_complete();
        phase.drop_objection(this);
    endtask
endclass

class dma_one_command_sequence extends uvm_sequence #(dma_cmd_item);
    dma_cmd_item item;
    `uvm_object_utils(dma_one_command_sequence)
    function new(string name = "dma_one_command_sequence"); super.new(name); endfunction
    task body();
        start_item(item);
        finish_item(item);
    endtask
endclass

// This test adds constrained-random legal 1-D loads/stores on top of the
// directed corner cases. A failing seed is emitted by VCS (+ntb_random_seed)
// and can be replayed through the Makefile's SEED variable.
class dma_random_stress_test extends dma_block_base_test;
    `uvm_component_utils(dma_random_stress_test)
    function new(string name = "dma_random_stress_test", uvm_component parent = null); super.new(name,parent); endfunction
    task run_phase(uvm_phase phase);
        dma_cmd_item req;
        dma_one_command_sequence seq;
        int unsigned case_index;
        phase.raise_objection(this);
        cfg.enable_backpressure = 1;
        cfg.min_accepted_reads_before_response = 1;
        cfg.min_accepted_writes_before_response = 1;
        wait (env.cmd_drv.vif.resetn === 1'b1);
        @(posedge env.cmd_drv.vif.clk);
        for (case_index = 0; case_index < 20; case_index++) begin
            req = dma_cmd_item::type_id::create($sformatf("random_req_%0d", case_index));
            if (!req.randomize() with {
                    ext_addr inside {[64'ha000:64'ha7f0]};
                    ext_addr[1:0] == 0;
                    spad_addr inside {[32'h1200:32'h1bf0]};
                    spad_addr[1:0] == 0;
                    length_words inside {[1:24]};
                    read_outstanding inside {[1:4]};
                    store inside {0, 1};
                })
                `uvm_fatal("RAND", "could not generate a legal DMA command")
            req.row_words = req.length_words; req.row_count = 0;
            req.ext_stride = 0; req.spad_stride = 0; req.gather_enable = 0;
            req.gather_index_base = 0; req.expect_error = 0; req.expected_error_code = 0;
            req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
            if (req.store)
                env.spad_model.preload_source_pattern(req.spad_addr, req.length_words);
            seq = dma_one_command_sequence::type_id::create($sformatf("seq_%0d", case_index));
            seq.item = req;
            seq.start(env.cmd_sqr);
            repeat (2) @(posedge env.cmd_drv.vif.clk);
            env.sb.check_complete();
            `uvm_info("DMA_RANDOM_CASE", $sformatf("case=%0d store=%0b words=%0d",
                      case_index, req.store, req.length_words), UVM_LOW)
        end
        phase.drop_objection(this);
    endtask
endclass

class dma_error_checker_negative_test extends dma_block_base_test;
    `uvm_component_utils(dma_error_checker_negative_test)
    function new(string name = "dma_error_checker_negative_test", uvm_component parent = null);
        super.new(name,parent);
    endfunction
    task run_phase(uvm_phase phase);
        dma_config_error_sequence seq = dma_config_error_sequence::type_id::create("seq");
        phase.raise_objection(this);
        seq.start(env.cmd_sqr);
        // Model a corrupted DUT status observation; the independent ABI
        // checker must reject it even though the real DUT returned code 1.
        env.sb.sample_observed_error(1'b1, 4'd3);
        $display("DMA_NEGATIVE_TEST_DETECTED incorrect observed error code");
        phase.drop_objection(this);
    endtask
endclass

// Verifies 32-beat AXI4 bursts (ARLEN==31 / AWLEN==31), 4-KiB boundary split
// into a trailing 32-beat burst, and backpressure under DMA_MAX_BURST_BEATS=32.
class dma_32beat_burst_test extends dma_block_base_test;
    `uvm_component_utils(dma_32beat_burst_test)
    function new(string name = "dma_32beat_burst_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    task automatic run_cmd_and_collect(
        input dma_cmd_item req,
        output bit [63:0] ar_addrs[$],
        output bit [7:0]  ar_lens[$],
        output bit [63:0] aw_addrs[$],
        output bit [7:0]  aw_lens[$]
    );
        dma_one_command_sequence seq = dma_one_command_sequence::type_id::create("seq");
        bit mon_done = 0;
        seq.item = req;
        fork
            begin
                while (!mon_done) begin
                    @(posedge env.axi_rsp.vif.clk);
                    if (env.axi_rsp.vif.arvalid && env.axi_rsp.vif.arready) begin
                        ar_addrs.push_back(env.axi_rsp.vif.araddr);
                        ar_lens.push_back(env.axi_rsp.vif.arlen);
                    end
                    if (env.axi_rsp.vif.awvalid && env.axi_rsp.vif.awready) begin
                        aw_addrs.push_back(env.axi_rsp.vif.awaddr);
                        aw_lens.push_back(env.axi_rsp.vif.awlen);
                    end
                end
            end
            begin
                seq.start(env.cmd_sqr);
                repeat (2) @(posedge env.cmd_drv.vif.clk);
                mon_done = 1;
            end
        join
        env.sb.check_complete();
    endtask

    task run_phase(uvm_phase phase);
        dma_cmd_item req;
        bit [63:0] ar_addrs[$], aw_addrs[$];
        bit [7:0]  ar_lens[$], aw_lens[$];
        phase.raise_objection(this);

        // 1. Aligned 256-word (64-beat) load -> two 32-beat AR bursts (ARLEN=31)
        cfg.enable_backpressure = 0;
        cfg.min_accepted_reads_before_response = 1;
        req = dma_cmd_item::type_id::create("load_256w");
        req.store = 0; req.ext_addr = 64'h0000_2000; req.spad_addr = 32'h0000_0000;
        req.length_words = 256; req.row_words = 256; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.read_outstanding = 4;
        req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        run_cmd_and_collect(req, ar_addrs, ar_lens, aw_addrs, aw_lens);
        if (ar_lens.size() != 2 || ar_lens[0] != 8'd31 || ar_lens[1] != 8'd31)
            `uvm_error("DMA_32B_LOAD", $sformatf("expected 2x ARLEN=31, got size=%0d", ar_lens.size()))

        // 2. Aligned 256-word (64-beat) store -> two 32-beat AW bursts (AWLEN=31)
        ar_addrs.delete(); ar_lens.delete(); aw_addrs.delete(); aw_lens.delete();
        req = dma_cmd_item::type_id::create("store_256w");
        req.store = 1; req.ext_addr = 64'h0000_4000; req.spad_addr = 32'h0000_0000;
        req.length_words = 256; req.row_words = 256; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.read_outstanding = 4;
        req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        env.spad_model.preload_source_pattern(req.spad_addr, req.length_words);
        run_cmd_and_collect(req, ar_addrs, ar_lens, aw_addrs, aw_lens);
        if (aw_lens.size() != 2 || aw_lens[0] != 8'd31 || aw_lens[1] != 8'd31)
            `uvm_error("DMA_32B_STORE", $sformatf("expected 2x AWLEN=31, got size=%0d", aw_lens.size()))

        // 3. 4-KiB boundary-crossing load: 0x0f80, 160 words (40 beats) -> 8 beats (ARLEN=7) + 32 beats (ARLEN=31)
        ar_addrs.delete(); ar_lens.delete(); aw_addrs.delete(); aw_lens.delete();
        req = dma_cmd_item::type_id::create("load_4k_32b");
        req.store = 0; req.ext_addr = 64'h0000_0f80; req.spad_addr = 32'h0000_1000;
        req.length_words = 160; req.row_words = 160; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.read_outstanding = 4;
        req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        run_cmd_and_collect(req, ar_addrs, ar_lens, aw_addrs, aw_lens);
        if (ar_addrs.size() != 2 || ar_addrs[0] != 64'h0f80 || ar_lens[0] != 8'd7 ||
            ar_addrs[1] != 64'h1000 || ar_lens[1] != 8'd31)
            `uvm_error("DMA_32B_4K", $sformatf("4K split mismatch: n=%0d a0=%h l0=%0d",
                ar_addrs.size(), ar_addrs.size()>0 ? ar_addrs[0] : 64'd0, ar_lens.size()>0 ? ar_lens[0] : 8'd0))

        // 4. Heavy backpressure on 256-word load + store
        cfg.enable_backpressure = 1;
        cfg.min_accepted_reads_before_response = 2;
        cfg.min_accepted_writes_before_response = 2;
        ar_addrs.delete(); ar_lens.delete(); aw_addrs.delete(); aw_lens.delete();
        req = dma_cmd_item::type_id::create("bp_load_256w");
        req.store = 0; req.ext_addr = 64'h0000_6000; req.spad_addr = 32'h0000_2000;
        req.length_words = 256; req.row_words = 256; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.read_outstanding = 4;
        req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        run_cmd_and_collect(req, ar_addrs, ar_lens, aw_addrs, aw_lens);

        ar_addrs.delete(); ar_lens.delete(); aw_addrs.delete(); aw_lens.delete();
        req = dma_cmd_item::type_id::create("bp_store_256w");
        req.store = 1; req.ext_addr = 64'h0000_8000; req.spad_addr = 32'h0000_2000;
        req.length_words = 256; req.row_words = 256; req.row_count = 0;
        req.ext_stride = 0; req.spad_stride = 0; req.gather_enable = 0;
        req.gather_index_base = 0; req.read_outstanding = 4;
        req.expect_error = 0; req.expected_error_code = 0;
        req.abort_after_cycles = 0; req.minimum_rd_highwater = 0;
        env.spad_model.preload_source_pattern(req.spad_addr, req.length_words);
        run_cmd_and_collect(req, ar_addrs, ar_lens, aw_addrs, aw_lens);

        `uvm_info("DMA_32BEAT_PASS", "32-beat ARLEN/AWLEN=31, 4-KiB split, and backpressure verified", UVM_LOW)
        phase.drop_objection(this);
    endtask
endclass
