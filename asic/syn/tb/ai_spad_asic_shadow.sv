`timescale 1ns / 1ps
// Runs the ASIC scratchpad next to the behavioural reference on the same
// requests and compares every read response. Bound into ai_scratchpad (VCS
// branch), so it works in the unit test and in any real-top simulation.
// A response whose reference parity flag is set is not compared: tests inject
// parity by editing the reference arrays, which the shadow cannot see.
module ai_spad_asic_shadow #(parameter integer WORDS_PER_BANK = 32768) (
    input wire clk,
    input wire host_valid, input wire host_write,
    input wire [31:0] host_addr, input wire [31:0] host_wdata, input wire [3:0] host_wstrb,
    input wire compute_valid, input wire compute_write,
    input wire [31:0] compute_addr, input wire [31:0] compute_wdata,
    input wire line_valid, input wire line_write,
    input wire [31:0] line_addr, input wire [127:0] line_wdata, input wire [15:0] line_wstrb,
    input wire banked_read_valid, input wire [31:0] banked_addr,
    input wire [3:0] cnm_read_valid,
    input wire [31:0] cnm_addr0, input wire [31:0] cnm_addr1,
    input wire [31:0] cnm_addr2, input wire [31:0] cnm_addr3,
    input wire host_access_ok, input wire compute_access_ok, input wire line_access_ok,
    input wire banked_access_ok, input wire [3:0] cnm_ok,
    input wire host_error, input wire line_error,
    input wire [31:0] host_rdata, input wire host_parity_error,
    input wire [31:0] compute_rdata, input wire compute_parity_error,
    input wire [127:0] line_rdata, input wire [3:0] line_parity_error,
    input wire [127:0] banked_data, input wire [3:0] banked_parity_error,
    input wire [127:0] cnm_data, input wire [3:0] cnm_parity_error
);
    wire [31:0] a_host, a_compute, ab0, ab1, ab2, ab3, ac0, ac1, ac2, ac3;
    wire [127:0] a_line;
    wire a_host_err, a_line_err, a_host_p, a_compute_p;
    wire [3:0] a_line_p, a_banked_p, a_cnm_p;
    ai_scratchpad_asic #(.WORDS_PER_BANK(WORDS_PER_BANK)) asic_u (
        .clk, .host_valid, .host_write, .host_addr, .host_wdata, .host_wstrb,
        .host_rdata(a_host), .host_error(a_host_err), .host_parity_error(a_host_p),
        .compute_valid, .compute_write, .compute_addr, .compute_wdata,
        .compute_rdata(a_compute), .compute_parity_error(a_compute_p),
        .line_valid, .line_write, .line_addr, .line_wdata, .line_wstrb,
        .line_rdata(a_line), .line_parity_error(a_line_p), .line_error(a_line_err),
        .banked_read_valid, .banked_addr,
        .banked_data0(ab0), .banked_data1(ab1), .banked_data2(ab2), .banked_data3(ab3),
        .banked_parity_error(a_banked_p),
        .cnm_read_valid, .cnm_addr0, .cnm_addr1, .cnm_addr2, .cnm_addr3,
        .cnm_data0(ac0), .cnm_data1(ac1), .cnm_data2(ac2), .cnm_data3(ac3),
        .cnm_parity_error(a_cnm_p));

    // Class tags two cycles after the request.
    reg [4:0] tag1 = 0, tag2 = 0;
    reg [3:0] cnm1 = 0, cnm2 = 0;
    longint unsigned n_host = 0, n_compute = 0, n_line = 0, n_banked = 0, n_cnm = 0;
    longint unsigned n_back2back = 0, n_skipped = 0, n_unwritten = 0, n_fail = 0;

    task automatic chk(input string name, input [127:0] ref_d, input [127:0] dut_d,
                       input ref_p, input dut_p);
        if (ref_p === 1'b1) n_skipped++;
        // Never-written words are X in both memories.
        else if ((^ref_d) === 1'bx || ref_p === 1'bx) n_unwritten++;
        else if (ref_d !== dut_d || dut_p !== 1'b0) begin
            n_fail++;
            if (n_fail < 20)
                $display("SPAD_ASIC_MISMATCH %s t=%0t ref=%h asic=%h asic_parity=%b",
                         name, $time, ref_d, dut_d, dut_p);
        end
    endtask

    // Skip time 0: the reference drives its error outputs from always @(*), which
    // has not run yet and is still X there.
    always @(negedge clk) if ($time != 0) begin
        if (host_valid && a_host_err !== host_error) begin
            n_fail++; $display("SPAD_ASIC_MISMATCH host_error t=%0t", $time);
        end
        if (a_line_err !== line_error) begin
            n_fail++; $display("SPAD_ASIC_MISMATCH line_error t=%0t", $time);
        end
        if (tag2[0]) begin n_host++; chk("host", host_rdata, a_host, host_parity_error, a_host_p); end
        if (tag2[1]) begin n_compute++; chk("compute", compute_rdata, a_compute, compute_parity_error, a_compute_p); end
        if (tag2[2]) begin n_line++; for (int i=0;i<4;i++)
            chk("line", line_rdata[i*32+:32], a_line[i*32+:32], line_parity_error[i], a_line_p[i]); end
        if (tag2[3]) begin n_banked++; begin logic [127:0] d; d = {ab3,ab2,ab1,ab0}; for (int i=0;i<4;i++)
            chk("banked", banked_data[i*32+:32], d[i*32+:32], banked_parity_error[i], a_banked_p[i]); end end
        if (tag2[4]) begin n_cnm++; begin logic [127:0] d; d = {ac3,ac2,ac1,ac0}; for (int i=0;i<4;i++)
            if (cnm2[i]) chk("cnm", cnm_data[i*32+:32], d[i*32+:32], cnm_parity_error[i], a_cnm_p[i]); end end
        if (|tag2 && |tag1) n_back2back++;
    end
    always @(posedge clk) begin
        tag2 <= tag1; cnm2 <= cnm1;
        cnm1 <= cnm_ok;
        tag1 <= {!line_access_ok && |cnm_ok,
                 !line_access_ok && !(|cnm_ok) && banked_access_ok,
                 line_access_ok && !line_write,
                 !line_access_ok && !(|cnm_ok) && !banked_access_ok && compute_access_ok && !compute_write,
                 host_access_ok && !host_write};
    end
    final $display("SPAD_ASIC_SHADOW_%s host=%0d compute=%0d line=%0d banked=%0d cnm=%0d back_to_back=%0d skipped_parity=%0d unwritten=%0d mismatches=%0d",
        n_fail == 0 ? "PASS" : "FAIL", n_host, n_compute, n_line, n_banked, n_cnm,
        n_back2back, n_skipped, n_unwritten, n_fail);
endmodule

bind ai_scratchpad ai_spad_asic_shadow #(.WORDS_PER_BANK(WORDS_PER_BANK)) asic_shadow_u (
    .*,
    .cnm_ok({cnm_lane_access3, cnm_lane_access2, cnm_lane_access1, cnm_lane_access0}),
    .banked_data({banked_data3, banked_data2, banked_data1, banked_data0}),
    .cnm_data({cnm_data3, cnm_data2, cnm_data1, cnm_data0}));
