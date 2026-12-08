`timescale 1ns / 1ps
// Unit test: random mixed traffic through the reference scratchpad, with the
// ASIC implementation compared by the bound shadow, then parity injection into
// the ASIC storage itself.
module tb_spad_asic;
    localparam integer W = 32768;
    reg clk = 0; always #5 clk = ~clk;
    reg host_valid=0, host_write=0, compute_valid=0, compute_write=0, line_valid=0, line_write=0, banked_read_valid=0;
    reg [31:0] host_addr=0, host_wdata=0, compute_addr=0, compute_wdata=0, line_addr=0, banked_addr=0;
    reg [31:0] cnm_addr0=0, cnm_addr1=0, cnm_addr2=0, cnm_addr3=0;
    reg [3:0] host_wstrb=0, cnm_read_valid=0; reg [15:0] line_wstrb=0; reg [127:0] line_wdata=0;
    wire [31:0] host_rdata, compute_rdata, b0,b1,b2,b3,c0,c1,c2,c3; wire [127:0] line_rdata;
    wire host_error, host_parity_error, compute_parity_error, line_error;
    wire [3:0] line_parity_error, banked_parity_error, cnm_parity_error;
    ai_scratchpad #(.WORDS_PER_BANK(W)) dut (.*, .banked_data0(b0), .banked_data1(b1), .banked_data2(b2),
        .banked_data3(b3), .cnm_data0(c0), .cnm_data1(c1), .cnm_data2(c2), .cnm_data3(c3));
    // Addresses cluster on a few rows around every 4096-row macro boundary and
    // the array ends, so reads hit written data and slices change back to back.
    function automatic [31:0] rnd_row();
        int s = $urandom_range(0, 7);
        return s*4096 + ($urandom_range(0,1) ? $urandom_range(0,7) : 4088 + $urandom_range(0,7));
    endfunction
    function automatic [31:0] wa(); return (rnd_row()<<4) | ($urandom_range(0,3)<<2); endfunction
    task idle(); {host_valid,compute_valid,line_valid,banked_read_valid}=0; cnm_read_valid=0; endtask
    int errors = 0, k;
    initial begin
        // Preload every row used by rnd_row through line writes.
        for (int s=0; s<8; s++) for (int r=0; r<16; r++) begin
            @(posedge clk); #1; idle(); line_valid=1; line_write=1; line_wstrb='1;
            line_addr=(s*4096 + (r<8 ? r : 4080+r))<<4;
            line_wdata={$urandom,$urandom,$urandom,$urandom};
        end
        for (int n=0; n<400000; n++) begin
            @(posedge clk); #1; idle();
            k = $urandom_range(0,15);
            host_addr=wa(); host_write=$urandom; host_wdata=$urandom; host_wstrb=$urandom;
            compute_addr=wa(); compute_write=$urandom; compute_wdata=$urandom;
            line_addr=rnd_row()<<4; line_write=$urandom; line_wstrb=$urandom; line_wdata={$urandom,$urandom,$urandom,$urandom};
            banked_addr=rnd_row()<<4;
            cnm_addr0=(rnd_row()<<4); cnm_addr1=(rnd_row()<<4)|4; cnm_addr2=(rnd_row()<<4)|8; cnm_addr3=(rnd_row()<<4)|12;
            if (k<3) host_valid=1;
            else if (k<6) compute_valid=1;
            else if (k<9) line_valid=1;
            else if (k<11) banked_read_valid=1;
            else if (k<13) cnm_read_valid=$urandom;
            else if (k==13) begin host_valid=1; compute_valid=1; end          // conflict: host loses
            else if (k==14) case ($urandom_range(0,4))                        // range/alignment errors
                0: begin host_valid=1; host_addr=32'h80000; end
                1: begin compute_valid=1; compute_addr=32'h80000+($urandom_range(0,9)<<2); end
                2: begin line_valid=1; line_addr=32'h80000; end
                3: begin banked_read_valid=1; banked_addr=32'h7fff4; end
                4: begin host_valid=1; host_addr=host_addr|2; end
            endcase
        end
        @(posedge clk); #1; idle(); repeat (4) @(posedge clk);
        // Flip one stored data bit, then one parity bit, in the ASIC macros.
        for (int t=0; t<2; t++) begin
            compute_valid=1; compute_write=1; compute_addr=32'h10000; compute_wdata=32'hdead_0001; // bank0 row 4096
            @(posedge clk); #1; idle();
            @(posedge clk); #1;
            if (t==0) dut.asic_shadow_u.asic_u.g_bank[0].g_slice[1].data_sram_u.mem[0][5] ^= 1'b1;
            else      dut.asic_shadow_u.asic_u.g_bank[0].parity_sram_u.mem[512][0] ^= 1'b1;
            banked_read_valid=1; banked_addr=32'h10000; @(posedge clk); #1; idle(); @(posedge clk); #1;
            if (dut.asic_shadow_u.a_banked_p !== 4'b0001) begin errors++; $display("PARITY_INJECT_FAIL t=%0d p=%b", t, dut.asic_shadow_u.a_banked_p); end
            @(posedge clk); #1;
            if (dut.asic_shadow_u.a_banked_p !== 4'b0000) begin errors++; $display("PARITY_STICKY_FAIL"); end
        end
        // The injected reads are the only mismatches the shadow may report.
        if (dut.asic_shadow_u.n_fail != 2) begin errors++; $display("UNEXPECTED mismatches=%0d", dut.asic_shadow_u.n_fail); end
        dut.asic_shadow_u.n_fail -= 2;
        if (errors == 0) $display("SPAD_ASIC_UNIT_PASS cycles=400000 parity_injections=2");
        else $display("SPAD_ASIC_UNIT_FAIL errors=%0d", errors);
        $finish;
    end
endmodule
