`timescale 1ns/1ps

// Pure port-level X/Z and AXI protocol monitor bound to ai_accel_top.
// Works identically on both RTL reference and synthesized gate-level netlist.
module gls_top_monitor (
    input logic         aclk,
    input logic         aresetn,
    input logic         s_axi_awready,
    input logic         s_axi_wready,
    input logic [1:0]   s_axi_bresp,
    input logic         s_axi_bvalid,
    input logic         s_axi_arready,
    input logic [31:0]  s_axi_rdata,
    input logic [1:0]   s_axi_rresp,
    input logic         s_axi_rvalid,
    input logic         irq,
    input logic         m_axi_arvalid,
    input logic [3:0]   m_axi_arid,
    input logic [63:0]  m_axi_araddr,
    input logic [7:0]   m_axi_arlen,
    input logic [2:0]   m_axi_arsize,
    input logic [1:0]   m_axi_arburst,
    input logic         m_axi_arready,
    input logic         m_axi_rready,
    input logic         m_axi_awvalid,
    input logic [3:0]   m_axi_awid,
    input logic [63:0]  m_axi_awaddr,
    input logic [7:0]   m_axi_awlen,
    input logic [2:0]   m_axi_awsize,
    input logic [1:0]   m_axi_awburst,
    input logic         m_axi_awready,
    input logic         m_axi_wvalid,
    input logic [127:0] m_axi_wdata,
    input logic [15:0]  m_axi_wstrb,
    input logic         m_axi_wlast,
    input logic         m_axi_wready,
    input logic         m_axi_bready
);
    int unsigned post_rst_cycles = 0;
    int unsigned xz_violations   = 0;
    int unsigned proto_violations = 0;
    bit inject_xz_en             = 1'b0;
    bit inject_axi_proto_en      = 1'b0;
    bit inject_xz_done           = 1'b0;
    bit inject_proto_done        = 1'b0;

    initial begin
        void'($value$plusargs("GLS_INJECT_XZ=%b", inject_xz_en));
        void'($value$plusargs("GLS_INJECT_AXI_PROTO=%b", inject_axi_proto_en));
    end

    logic prev_arvalid = 1'b0;
    logic prev_awvalid = 1'b0;
    logic prev_wvalid  = 1'b0;
    logic prev_arready = 1'b0;
    logic prev_awready = 1'b0;
    logic prev_wready  = 1'b0;

    task automatic flag_xz(input string sig_name);
        xz_violations++;
        if (xz_violations <= 16)
            $display("GLS_XZ_ERROR t=%0t signal=%s", $time, sig_name);
    endtask

    always @(posedge aclk) begin
        if (!aresetn) begin
            post_rst_cycles <= 0;
            prev_arvalid    <= 1'b0;
            prev_awvalid    <= 1'b0;
            prev_wvalid     <= 1'b0;
            prev_arready    <= 1'b0;
            prev_awready    <= 1'b0;
            prev_wready     <= 1'b0;
        end else begin
            if (post_rst_cycles < 10)
                post_rst_cycles <= post_rst_cycles + 1;

            // Gate 1 G06: Check all valid/ready/irq control outputs after 2 cycles of reset release
            if (post_rst_cycles >= 2) begin
                if ($isunknown(s_axi_awready)) flag_xz("s_axi_awready");
                if ($isunknown(s_axi_wready))  flag_xz("s_axi_wready");
                if ($isunknown(s_axi_bvalid))  flag_xz("s_axi_bvalid");
                if ($isunknown(s_axi_arready)) flag_xz("s_axi_arready");
                if ($isunknown(s_axi_rvalid))  flag_xz("s_axi_rvalid");
                if ($isunknown(irq))           flag_xz("irq");
                if ($isunknown(m_axi_arvalid)) flag_xz("m_axi_arvalid");
                if ($isunknown(m_axi_rready))  flag_xz("m_axi_rready");
                if ($isunknown(m_axi_awvalid)) flag_xz("m_axi_awvalid");
                if ($isunknown(m_axi_wvalid))  flag_xz("m_axi_wvalid");
                if ($isunknown(m_axi_bready))  flag_xz("m_axi_bready");

                if (s_axi_bvalid === 1'b1 && $isunknown(s_axi_bresp)) flag_xz("s_axi_bresp");
                if (s_axi_rvalid === 1'b1 && ($isunknown(s_axi_rdata) || $isunknown(s_axi_rresp)))
                    flag_xz("s_axi_r_payload");

                if (inject_xz_en && !inject_xz_done && post_rst_cycles == 6) begin
                    logic [31:0] inj_val;
                    inj_val = 32'hxxxx_xxxx;
                    inject_xz_done = 1'b1;
                    if ($isunknown(inj_val)) flag_xz("injected_s_axi_rdata");
                end

                if (m_axi_arvalid === 1'b1 &&
                    ($isunknown(m_axi_arid) || $isunknown(m_axi_araddr) ||
                     $isunknown(m_axi_arlen) || $isunknown(m_axi_arsize) ||
                     $isunknown(m_axi_arburst)))
                    flag_xz("m_axi_ar_payload");

                if (m_axi_awvalid === 1'b1 &&
                    ($isunknown(m_axi_awid) || $isunknown(m_axi_awaddr) ||
                     $isunknown(m_axi_awlen) || $isunknown(m_axi_awsize) ||
                     $isunknown(m_axi_awburst)))
                    flag_xz("m_axi_aw_payload");

                if (m_axi_wvalid === 1'b1 &&
                    ($isunknown(m_axi_wdata) || $isunknown(m_axi_wstrb) || $isunknown(m_axi_wlast)))
                    flag_xz("m_axi_w_payload");

                // AXI4 valid stability during backpressure
                if (inject_axi_proto_en && !inject_proto_done && m_axi_arvalid === 1'b1) begin
                    logic inj_arvalid;
                    inj_arvalid = 1'b0;
                    inject_proto_done = 1'b1;
                    if (inj_arvalid !== 1'b1) begin
                        proto_violations++;
                        $display("GLS_PROTO_ERROR t=%0t injected m_axi_arvalid drop before arready", $time);
                    end
                end
                if (prev_arvalid && !prev_arready && (m_axi_arvalid !== 1'b1)) begin
                    proto_violations++;
                    if (proto_violations <= 16)
                        $display("GLS_PROTO_ERROR t=%0t m_axi_arvalid dropped before arready", $time);
                end
                if (prev_awvalid && !prev_awready && (m_axi_awvalid !== 1'b1)) begin
                    proto_violations++;
                    if (proto_violations <= 16)
                        $display("GLS_PROTO_ERROR t=%0t m_axi_awvalid dropped before awready", $time);
                end
                if (prev_wvalid && !prev_wready && (m_axi_wvalid !== 1'b1)) begin
                    proto_violations++;
                    if (proto_violations <= 16)
                        $display("GLS_PROTO_ERROR t=%0t m_axi_wvalid dropped before wready", $time);
                end
            end

            prev_arvalid <= (m_axi_arvalid === 1'b1);
            prev_awvalid <= (m_axi_awvalid === 1'b1);
            prev_wvalid  <= (m_axi_wvalid === 1'b1);
            prev_arready <= (m_axi_arready === 1'b1);
            prev_awready <= (m_axi_awready === 1'b1);
            prev_wready  <= (m_axi_wready === 1'b1);
        end
    end
endmodule

bind ai_accel_top gls_top_monitor u_gls_top_monitor (
    .aclk(aclk),
    .aresetn(aresetn),
    .s_axi_awready(s_axi_awready),
    .s_axi_wready(s_axi_wready),
    .s_axi_bresp(s_axi_bresp),
    .s_axi_bvalid(s_axi_bvalid),
    .s_axi_arready(s_axi_arready),
    .s_axi_rdata(s_axi_rdata),
    .s_axi_rresp(s_axi_rresp),
    .s_axi_rvalid(s_axi_rvalid),
    .irq(irq),
    .m_axi_arvalid(m_axi_arvalid),
    .m_axi_arid(m_axi_arid),
    .m_axi_araddr(m_axi_araddr),
    .m_axi_arlen(m_axi_arlen),
    .m_axi_arsize(m_axi_arsize),
    .m_axi_arburst(m_axi_arburst),
    .m_axi_arready(m_axi_arready),
    .m_axi_rready(m_axi_rready),
    .m_axi_awvalid(m_axi_awvalid),
    .m_axi_awid(m_axi_awid),
    .m_axi_awaddr(m_axi_awaddr),
    .m_axi_awlen(m_axi_awlen),
    .m_axi_awsize(m_axi_awsize),
    .m_axi_awburst(m_axi_awburst),
    .m_axi_awready(m_axi_awready),
    .m_axi_wvalid(m_axi_wvalid),
    .m_axi_wdata(m_axi_wdata),
    .m_axi_wstrb(m_axi_wstrb),
    .m_axi_wlast(m_axi_wlast),
    .m_axi_wready(m_axi_wready),
    .m_axi_bready(m_axi_bready)
);

`ifdef GLS_BIND_ICG
// Per-ICG probe for Gate 3 Clock Gating Verification across all 6 compute engines.
module gls_icg_probe #(
    parameter string NAME = "icg"
)(
    input logic aresetn,
    input logic CLK,
    input logic EN,
    input logic ENCLK,
    input logic TE
);
    int unsigned active_cycles       = 0;
    int unsigned sleep_cycles        = 0;
    int unsigned sleep_to_wake_edges = 0;
    int unsigned wake_to_sleep_edges = 0;
    int unsigned te_high_cycles      = 0;
    int unsigned en_xz_cycles        = 0;
    int unsigned glitch_events       = 0;

    int unsigned rst_rel_cycles = 0;
    logic prev_en     = 1'b0;
    logic sampled_en  = 1'b0;
    logic prev_enclk  = 1'b0;
    bit   inject_glitch_en   = 1'b0;
    bit   inject_glitch_done = 1'b0;

    initial begin
        if (NAME == "matrix_ctrl")
            void'($value$plusargs("GLS_INJECT_ICG_GLITCH=%b", inject_glitch_en));
    end

    always @(posedge CLK) begin
        if (!aresetn) begin
            rst_rel_cycles <= 0;
            prev_en        <= 1'b0;
            sampled_en     <= 1'b0;
        end else begin
            if (rst_rel_cycles < 10)
                rst_rel_cycles <= rst_rel_cycles + 1;

            if (rst_rel_cycles >= 3) begin
                if ($isunknown(EN)) begin
                    en_xz_cycles++;
                end else if (EN === 1'b1) begin
                    active_cycles++;
                    if (prev_en === 1'b0) sleep_to_wake_edges++;
                end else begin
                    sleep_cycles++;
                    if (prev_en === 1'b1) wake_to_sleep_edges++;
                end

                if (TE !== 1'b0)
                    te_high_cycles++;

                sampled_en <= (EN === 1'b1);
                prev_en    <= (EN === 1'b1);
            end
        end
    end

    // Race-free functional ICG check at negedge CLK:
    // If EN was 0 at posedge CLK (and TE=0), ENCLK must have remained 0.
    // If EN was 1 at posedge CLK, ENCLK must be 1 while CLK=1 (checked just before negedge).
    always @(negedge CLK) begin
        if (aresetn && rst_rel_cycles >= 4) begin
            logic eff_enclk;
            eff_enclk = ENCLK;
            if (inject_glitch_en && !inject_glitch_done && !sampled_en && TE === 1'b0) begin
                eff_enclk = 1'b1;
                inject_glitch_done = 1'b1;
            end
            if (!sampled_en && TE === 1'b0 && eff_enclk !== 1'b0) begin
                glitch_events++;
                if (glitch_events <= 8)
                    $display("GLS_ICG_GLITCH name=%s t=%0t sampled_en=0 enclk=%b", NAME, $time, eff_enclk);
            end
        end
    end

    task automatic print_stats();
        $display("GLS_ICG_STATS name=%s active=%0d sleep=%0d wake_edges=%0d sleep_edges=%0d te_high=%0d en_xz=%0d glitch=%0d",
                 NAME, active_cycles, sleep_cycles, sleep_to_wake_edges, wake_to_sleep_edges,
                 te_high_cycles, en_xz_cycles, glitch_events);
    endtask
endmodule
`endif
