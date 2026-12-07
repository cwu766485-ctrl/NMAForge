// Base sequence: SPAD image preparation and one launch helper per engine.
// Each engine owns a 64 KiB window: A at +0x0000, B at +0x4000,
// bias at +0x8000 and the destination at +0xC000.
class ccl_base_seq extends uvm_sequence #(ccl_launch_item);
    `uvm_object_utils(ccl_base_seq)
    virtual ccl_launch_if vif;
    bit concurrent = 1'b0;   // 1: do not wait for each launch to finish
    function new(string name = "ccl_base_seq"); super.new(name); endfunction

    task pre_body();
        if (!uvm_config_db#(virtual ccl_launch_if)::get(m_sequencer, "", "lif", vif))
            `uvm_fatal("CCL_NOVIF", "sequence has no ccl_launch_if")
    endtask

    // An engine's window may only be rewritten once its previous launch has
    // completed and the scoreboard has checked it.
    task wait_engine_idle(int engine);
        do @(posedge vif.aclk);
        while (vif.engine_busy[engine] || vif.launch_valid || (outstanding[engine] != 0));
    endtask

    static function bit [31:0] win(int engine, int slot);
        return 32'h0001_0000 * engine + 32'h4000 * slot;
    endfunction

    // small signed INT8 lanes keep accumulations far from saturation
    function void fill_int8(bit [31:0] addr, int unsigned bytes, int lo = -8, int hi = 7);
        for (int unsigned i = 0; i < bytes; i++)
            ccl_mem_pkg::mem[addr + i] = 8'($urandom_range(hi - lo, 0) + lo);
    endfunction
    function void fill_word(bit [31:0] addr, int unsigned words, int lo = -64, int hi = 63);
        for (int unsigned i = 0; i < words; i++)
            ccl_mem_pkg::write_word(addr + 4*i, 32'($signed($urandom_range(hi - lo, 0) + lo)));
    endfunction
    // two halves per word; normal values in [0.5, 2) with random sign
    function void fill_half(bit [31:0] addr, int unsigned words, bit fp16);
        for (int unsigned i = 0; i < words; i++) begin
            bit [15:0] h[2];
            foreach (h[j]) h[j] = fp16 ? {1'($urandom), 5'($urandom_range(15, 14)), 10'($urandom)} :
                                         {1'($urandom), 8'($urandom_range(127, 126)), 7'($urandom)};
            ccl_mem_pkg::write_word(addr + 4*i, {h[1], h[0]});
        end
    endfunction
    function void clear_dst(bit [31:0] addr, int unsigned bytes);
        for (int unsigned i = 0; i < bytes; i++) ccl_mem_pkg::mem[addr + i] = 8'hcd;
    endfunction

    task launch(ccl_launch_item it);
        it.wait_done = !concurrent;
        start_item(it);
        finish_item(it);
    endtask

    function ccl_launch_item new_item(bit [7:0] op, int engine);
        ccl_launch_item it = ccl_launch_item::type_id::create($sformatf("op%02h", op));
        it.op = op;
        it.src0 = win(engine, 0); it.src1 = win(engine, 1);
        it.bias_base = win(engine, 2); it.dst = win(engine, 3);
        it.instance_count = 1;
        return it;
    endfunction

    // --- one legal launch per engine (parameters as in the full-chip cluster test)
    task scalar_dot(bit [15:0] words = 16);
        ccl_launch_item it = new_item(8'h10, 0);
        wait_engine_idle(0);
        fill_int8(it.src0, 4*words); fill_int8(it.src1, 4*words); clear_dst(it.dst, 64);
        it.length = words; it.k = words;
        launch(it);
    endtask
    task fp_dot(bit fp16 = 1, bit [15:0] n = 16);
        ccl_launch_item it = new_item(fp16 ? 8'h51 : 8'h50, 1);
        wait_engine_idle(1);
        fill_half(it.src0, n, fp16); fill_half(it.src1, n, fp16); clear_dst(it.dst, 64);
        it.length = n; it.k = n; it.m = 1; it.n = 1;
        launch(it);
    endtask
    task cnm_gemv();
        ccl_launch_item it = new_item(8'h21, 2);
        wait_engine_idle(2);
        fill_int8(it.src0, 'h400); fill_int8(it.src1, 'h400); clear_dst(it.dst, 256);
        it.m = 16; it.n = 1; it.length = 1; it.k = 1;
        launch(it);
    endtask
    task matrix_gemm(bit [15:0] m = 16, bit [15:0] n = 32, bit [15:0] k = 16, bit bias = 0,
                     bit [4:0] shift = 0, bit [1:0] act = 0);
        ccl_launch_item it = new_item(8'h30, 3);
        wait_engine_idle(3);
        fill_int8(it.src0, 'h4000); fill_int8(it.src1, 'h4000); clear_dst(it.dst, 'h4000);
        if (bias) fill_word(it.bias_base, 256);
        it.m = m; it.n = n; it.k = k; it.length = k; it.bias_enable = bias;
        it.shift = shift; it.activation = act;
        launch(it);
    endtask
    task sfu_gelu(bit [15:0] len = 64, bit silu = 0);
        ccl_launch_item it = new_item(silu ? 8'h37 : 8'h35, 4);
        wait_engine_idle(4);
        fill_word(it.src0, len, -512, 511); clear_dst(it.dst, 4*len);
        it.length = len; it.k = len;
        launch(it);
    endtask
    task conv3x3();
        ccl_launch_item it = new_item(8'h16, 5);
        wait_engine_idle(5);
        fill_int8(it.src0, 'h100); fill_int8(it.src1, 'h100); clear_dst(it.dst, 'h100);
        it.m = 3; it.n = 3; it.length = 9; it.k = 9;
        launch(it);
    endtask
    task kv_write(bit [15:0] len = 64);
        ccl_launch_item it = new_item(8'h43, 6);
        wait_engine_idle(6);
        fill_word(it.src0, len); clear_dst(it.dst, 4*len);
        it.src1 = 32'd0; it.length = len; it.k = len;
        it.aux0 = {16'd1, 16'd1}; it.src0_stride = 32'd16; it.src1_stride = 32'd64;
        launch(it);
    endtask
endclass

// One launch per engine, serially.
class ccl_smoke_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_smoke_seq)
    function new(string name = "ccl_smoke_seq"); super.new(name); endfunction
    task body();
        scalar_dot();
        fp_dot(1);
        fp_dot(0);
        cnm_gemv();
        matrix_gemm();
        sfu_gelu();
        conv3x3();
        kv_write();
    endtask
endclass

// Random mix of legal launches; engines overlap unless concurrent=0.
class ccl_random_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_random_seq)
    int unsigned launches = 40;
    function new(string name = "ccl_random_seq"); super.new(name); endfunction
    task body();
        repeat (launches) begin
            case ($urandom_range(6, 0))
                0: scalar_dot($urandom_range(64, 1));
                1: fp_dot($urandom_range(1, 0), $urandom_range(64, 1));
                2: cnm_gemv();
                3: case ($urandom_range(3, 0))
                       0: matrix_gemm(16, 32, 16, $urandom_range(1, 0), $urandom_range(4, 0), $urandom_range(2, 0));
                       1: matrix_gemm(16, 16, 16, $urandom_range(1, 0));
                       2: matrix_gemm(16, 32, 64);
                       default: matrix_gemm(32, 32, 16, $urandom_range(1, 0));
                   endcase
                4: sfu_gelu(4 * $urandom_range(64, 1), $urandom_range(1, 0));
                5: conv3x3();
                default: kv_write(4 * $urandom_range(32, 1));
            endcase
        end
        for (int e = 0; e < 7; e++) wait_engine_idle(e);
    endtask
endclass
