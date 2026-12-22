// DPI-C package bridging the portable C driver (nma_hal_dpi.c) to UVM agents.
package nma_sw_dpi_pkg;
    import uvm_pkg::*;
    import ai_accel_uvm_types_pkg::*;
    import ai_axil_agent_pkg::*;
    import ai_axi4_agent_pkg::*;
    import ai_accel_env_pkg::*;
    `include "uvm_macros.svh"

    // Bound by nma_sw_dpi_vseq before invoking nma_sw_test_entry.
    ai_accel_virtual_sequencer g_vsqr;
    ai_accel_env               g_env;

    // Import C entry point (implemented in nma_sw_dpi_bridge.c)
    import "DPI-C" context task nma_sw_test_entry(
        input  string       test_name,
        input  int unsigned seed,
        input  int unsigned case_id,
        output int          rc
    );

    // Exported SV tasks callable from C HAL (nma_hal_dpi.c)
    export "DPI-C" task nma_dpi_sv_reg_read;
    export "DPI-C" task nma_dpi_sv_reg_write;
    export "DPI-C" task nma_dpi_sv_ddr_write32;
    export "DPI-C" task nma_dpi_sv_ddr_read32;
    export "DPI-C" task nma_dpi_sv_wait_cycles;
    export "DPI-C" task nma_dpi_sv_r5_wait_phase;
    export "DPI-C" task nma_dpi_sv_hw_reset;
    export "DPI-C" task nma_dpi_sv_get_irq;
    export "DPI-C" task nma_dpi_sv_get_cycles;
    export "DPI-C" task nma_dpi_sv_obs_start;
    export "DPI-C" task nma_dpi_sv_obs_stop;
    export "DPI-C" task nma_dpi_sv_cfg_axi_slave;
    export "DPI-C" task nma_dpi_sv_set_test_ctrl;

    longint unsigned g_cycle_base;

    task automatic nma_dpi_sv_reg_read(
        input  int unsigned offset,
        output int unsigned val,
        output int unsigned resp
    );
        ai_axil_item tr;
        if (g_vsqr == null || g_vsqr.axil_sqr == null) begin
            val  = 32'h0;
            resp = 32'h2;
            return;
        end
        tr = ai_axil_item::type_id::create("dpi_rd");
        tr.is_write = 1'b0;
        tr.addr     = offset;
        tr.strb     = 4'h0;
        g_vsqr.axil_sqr.execute_item(tr);
        val  = tr.rdata;
        resp = {30'd0, tr.resp};
    endtask

    task automatic nma_dpi_sv_reg_write(
        input  int unsigned offset,
        input  int unsigned val,
        output int unsigned resp
    );
        ai_axil_item tr;
        if (g_vsqr == null || g_vsqr.axil_sqr == null) begin
            resp = 32'h2;
            return;
        end
        tr = ai_axil_item::type_id::create("dpi_wr");
        tr.is_write = 1'b1;
        tr.addr     = offset;
        tr.data     = val;
        tr.strb     = 4'hf;
        g_vsqr.axil_sqr.execute_item(tr);
        resp = {30'd0, tr.resp};
    endtask

    task automatic nma_dpi_sv_ddr_write32(
        input int unsigned word_addr,
        input int unsigned val
    );
        if (g_vsqr == null || g_vsqr.sys_vif == null) return;
        @(negedge g_vsqr.sys_vif.aclk);
        g_vsqr.sys_vif.ddr_word_addr <= word_addr;
        g_vsqr.sys_vif.ddr_wdata     <= val;
        g_vsqr.sys_vif.ddr_wr_valid  <= 1'b1;
        @(posedge g_vsqr.sys_vif.aclk);
        @(negedge g_vsqr.sys_vif.aclk);
        g_vsqr.sys_vif.ddr_wr_valid  <= 1'b0;
    endtask

    task automatic nma_dpi_sv_ddr_read32(
        input  int unsigned word_addr,
        output int unsigned val
    );
        if (g_vsqr == null || g_vsqr.sys_vif == null) begin
            val = 32'd0;
            return;
        end
        @(negedge g_vsqr.sys_vif.aclk);
        g_vsqr.sys_vif.ddr_word_addr <= word_addr;
        #1;
        val = g_vsqr.sys_vif.ddr_rdata;
    endtask

    task automatic nma_dpi_sv_r5_wait_phase(input int unsigned kind, output int unsigned hit);
        hit=0;
        if (g_vsqr == null || g_vsqr.sys_vif == null || kind>2) return;
        for (int i=0;i<20000;i++) begin
            @(posedge g_vsqr.sys_vif.aclk);
            if (g_vsqr.sys_vif.r5_phase[kind]) begin
                hit=1;
                $display("[R5_FAULT_PHASE] kind=%0d tick=%0d accepted=1",kind,$time/10);
                return;
            end
        end
    endtask

    task automatic nma_dpi_sv_wait_cycles(input int unsigned cycles);
        if (g_vsqr == null || g_vsqr.sys_vif == null) return;
        g_vsqr.sys_vif.wait_cycles(cycles == 0 ? 1 : cycles);
    endtask

    task automatic nma_dpi_sv_hw_reset(
        input int unsigned hold_cycles,
        input int unsigned reset_ddr
    );
        if (g_vsqr == null || g_vsqr.sys_vif == null) return;
        g_vsqr.sys_vif.pulse_dut_reset(
            hold_cycles == 0 ? 8 : hold_cycles,
            reset_ddr != 0
        );
    endtask

    task automatic nma_dpi_sv_get_irq(output int unsigned irq_val);
        if (g_vsqr == null || g_vsqr.sys_vif == null) begin
            irq_val = 0;
            return;
        end
        irq_val = g_vsqr.sys_vif.irq ? 32'd1 : 32'd0;
    endtask

    task automatic nma_dpi_sv_obs_start();
        g_vsqr.sys_vif.perf_observe = 1;
        g_vsqr.sys_vif.obs_overlap = 0;
        g_vsqr.sys_vif.obs_matrix_overlap = 0;
        g_vsqr.sys_vif.obs_dma_stall = 0;
        g_vsqr.sys_vif.obs_spad_contention = 0;
        g_vsqr.sys_vif.obs_host_conflict = 0;
        g_vsqr.sys_vif.obs_queue_sum = 0;
        g_vsqr.sys_vif.obs_queue_peak = 0;
        g_vsqr.sys_vif.obs_cycles = 0;
        g_vsqr.sys_vif.obs_desc = 0;
        g_vsqr.sys_vif.obs_cpl = 0;
        g_vsqr.sys_vif.obs_read_bus = 0;
        g_vsqr.sys_vif.obs_write_bus = 0;
        g_vsqr.sys_vif.obs_write_valid = 0;
    endtask

    task automatic nma_dpi_sv_obs_stop(output longint unsigned overlap,
                                      output longint unsigned matrix_overlap);
        g_vsqr.sys_vif.perf_observe = 0;
        overlap = g_vsqr.sys_vif.obs_overlap;
        matrix_overlap = g_vsqr.sys_vif.obs_matrix_overlap;
        `uvm_info("PHASE11_OBS", $sformatf("[PHASE11_OBS] overlap=%0d matrix_overlap=%0d dma_stall=%0d spad_contention=%0d host_conflict=%0d queue_sum=%0d queue_peak=%0d observed_cycles=%0d descriptors=%0d completions=%0d axi_dma_read_bus=%0d axi_dma_write_bus=%0d axi_dma_write_valid=%0d",
            overlap, matrix_overlap, g_vsqr.sys_vif.obs_dma_stall,
            g_vsqr.sys_vif.obs_spad_contention, g_vsqr.sys_vif.obs_host_conflict,
            g_vsqr.sys_vif.obs_queue_sum, g_vsqr.sys_vif.obs_queue_peak,
            g_vsqr.sys_vif.obs_cycles, g_vsqr.sys_vif.obs_desc, g_vsqr.sys_vif.obs_cpl,
            g_vsqr.sys_vif.obs_read_bus, g_vsqr.sys_vif.obs_write_bus,
            g_vsqr.sys_vif.obs_write_valid), UVM_LOW)
    endtask

    task automatic nma_dpi_sv_get_cycles(output longint unsigned cycles);
        cycles = $time / 10; // 10ns period (aclk #5)
    endtask

    task automatic nma_dpi_sv_cfg_axi_slave(
        input int unsigned ar_gap,
        input int unsigned aw_gap,
        input int unsigned r_gap,
        input int unsigned w_gap,
        input int unsigned jitter_en,
        input int unsigned ooo_en,
        input int          err_rd_word,
        input int          err_wr_word,
        input int          err_rd_id,
        input int unsigned rd_resp,
        input int unsigned wr_resp
    );
        if (g_vsqr == null || g_vsqr.sys_vif == null) return;
        @(negedge g_vsqr.sys_vif.aclk);
        g_vsqr.sys_vif.arready_gap             <= ar_gap;
        g_vsqr.sys_vif.awready_gap             <= aw_gap;
        g_vsqr.sys_vif.read_gap                <= r_gap;
        g_vsqr.sys_vif.wready_gap              <= w_gap;
        g_vsqr.sys_vif.jitter_enable           <= (jitter_en != 0);
        g_vsqr.sys_vif.ooo_read_enable         <= (ooo_en != 0);
        g_vsqr.sys_vif.inject_read_error_word  <= err_rd_word;
        g_vsqr.sys_vif.inject_write_error_word <= err_wr_word;
        g_vsqr.sys_vif.inject_read_error_id    <= err_rd_id;
        g_vsqr.sys_vif.inject_read_resp_code   <= rd_resp[1:0];
        g_vsqr.sys_vif.inject_write_resp_code  <= wr_resp[1:0];
        g_vsqr.sys_vif.slave_cfg_valid         <= 1'b1;
        @(posedge g_vsqr.sys_vif.aclk);
        @(negedge g_vsqr.sys_vif.aclk);
        g_vsqr.sys_vif.slave_cfg_valid         <= 1'b0;
    endtask

    task automatic nma_dpi_sv_set_test_ctrl(
        input int unsigned allow_axil_err,
        input int unsigned allow_axi4_err,
        input int unsigned require_mem_traffic
    );
        if (g_vsqr != null && g_vsqr.sys_vif != null) begin
            g_vsqr.sys_vif.allow_m_axi_error = (allow_axi4_err != 0);
        end
        if (g_env != null) begin
            if (g_env.scoreboard != null) begin
                g_env.scoreboard.allow_error_responses  = (allow_axil_err != 0 || allow_axi4_err != 0);
                g_env.scoreboard.expect_dma_read_error  = (allow_axi4_err != 0);
            end
            if (g_env.axi4_ledger != null) begin
                g_env.axi4_ledger.legacy_expect_dma_read_error = (allow_axi4_err != 0);
            end
            if (g_env.compute_scoreboard != null) begin
                g_env.compute_scoreboard.require_memory_traffic = (require_mem_traffic != 0);
            end
        end
    endtask
    task automatic run_c_test(
        input  string       test_name,
        input  int unsigned seed,
        input  int unsigned case_id,
        output int          rc
    );
        nma_sw_test_entry(test_name, seed, case_id, rc);
    endtask
endpackage
