// System-level control & reactive AXI4 slave bridge interface for top UVM.
// Decouples UVM virtual sequences and reactive slave driver from tb_ai_accel_uvm
// hierarchy paths, enabling reuse across RTL and gate-level netlist simulations.
interface ai_sys_ctrl_if(
    input  logic aclk,
    input  logic irq,
    output logic aresetn,
    output logic ddr_resetn,
    output logic allow_m_axi_error
);
    // Reactive AXI4 slave control registers (driven by ai_axi4_slave_driver,
    // mirrored into axi_memory_model in tb_ai_accel_uvm).
    logic        slave_cfg_valid;
    int          arready_gap;
    int          awready_gap;
    int          read_gap;
    int          wready_gap;
    bit          jitter_enable;
    bit          ooo_read_enable;
    int          inject_read_error_word;
    int          inject_write_error_word;
    int          inject_read_error_id;
    logic [1:0]  inject_read_resp_code;
    logic [1:0]  inject_write_resp_code;

    // Optional DDR backing-store access bridge for sequences.
    logic        ddr_wr_valid;
    int unsigned ddr_word_addr;
    logic [31:0] ddr_wdata;
    logic [31:0] ddr_rdata;
    int          ooo_read_swaps_obs;
    bit perf_observe;
    longint unsigned obs_overlap, obs_matrix_overlap, obs_dma_stall, obs_spad_contention;
    longint unsigned obs_host_conflict, obs_queue_sum, obs_queue_peak, obs_cycles;
    longint unsigned obs_desc, obs_cpl, obs_read_bus, obs_write_bus, obs_write_valid;


    initial begin
        aresetn                 = 1'b0;
        ddr_resetn              = 1'b0;
        allow_m_axi_error       = 1'b0;
        slave_cfg_valid         = 1'b0;
        arready_gap             = 0;
        awready_gap             = 0;
        read_gap                = 1;
        wready_gap              = 0;
        jitter_enable           = 1'b0;
        ooo_read_enable         = 1'b0;
        inject_read_error_word  = -1;
        inject_write_error_word = -1;
        inject_read_error_id    = -1;
        inject_read_resp_code   = 2'b10;
        inject_write_resp_code  = 2'b10;
        ddr_wr_valid            = 1'b0;
        ddr_word_addr           = 0;
        ddr_wdata               = 32'd0;
    end

    task automatic wait_cycles(input int unsigned n);
        repeat (n) @(posedge aclk);
    endtask

    task automatic pulse_dut_reset(input int unsigned hold_cycles = 8, input bit reset_ddr = 1'b0);
        @(negedge aclk);
        aresetn = 1'b0;
        if (reset_ddr) ddr_resetn = 1'b0;
        repeat (hold_cycles) @(posedge aclk);
        @(negedge aclk);
        aresetn = 1'b1;
        if (reset_ddr) ddr_resetn = 1'b1;
        repeat (2) @(posedge aclk);
    endtask

    task automatic wait_irq(input int unsigned timeout_cycles, output bit seen);
        int unsigned c;
        seen = 1'b0;
        for (c = 0; c < timeout_cycles; c++) begin
            @(posedge aclk);
            if (irq === 1'b1) begin
                seen = 1'b1;
                return;
            end
        end
    endtask
    // R5 read-only phase indicators, driven only by the research TB.
    wire [2:0] r5_phase;
endinterface
