// Base sequence: SPAD image preparation and one launch helper per engine.
// Each engine owns a 64 KiB window: A at +0x0000, B at +0x4000,
// bias at +0x8000 and the destination at +0xC000.
class ccl_base_seq extends uvm_sequence #(ccl_launch_item);
    `uvm_object_utils(ccl_base_seq)
    virtual ccl_launch_if vif;
    bit concurrent = 1'b0;   // 1: do not wait for each launch to finish
    int unsigned abort_after_next = 0;  // >0: the next launch pulses core_abort this many cycles later
    int unsigned reset_after_next = 0;  // >0: the next launch is followed by a reset
    bit [31:0]   watchdog_next = 0;     // watchdog_limit for the following launches
    int unsigned addr_off = 0;          // offset added to every operand address (back-to-back pairs)
    bit          no_wait = 1'b0;        // prep_launch does not wait for the engine to go idle
    fault_e      fault_next = F_NONE;   // fault armed on the next prep_launch/finish_launch
    fault_e      launch_fault_pending = F_NONE;
    int          parity_skip_max = -1;  // >=0: cap the reads skipped before a parity fault
    int unsigned out_bytes_hint = 0;    // >0: exact output size; F_PROT_WR may then fault mid-output
    int          acc_fill = 0;          // >0: prep_launch fills dst with old C values (GEMM accumulate); 2 = full range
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
        it.abort_after = abort_after_next;
        abort_after_next = 0;
        it.reset_after = reset_after_next;
        it.reset_cycles = $urandom_range(5, 1);
        reset_after_next = 0;
        it.watchdog = watchdog_next;
        begin
            int e = 0;
            bit [6:0] m = engine_mask(it.op);
            for (int i = 0; i < 7; i++) if (m[i]) e = i;
            launch_fault[e] = (it.abort_after != 0) ? F_ABORT :
                              (it.reset_after != 0) ? F_RESET : launch_fault_pending;
            launch_fault_pending = F_NONE;
        end
        start_item(it);
        finish_item(it);
    endtask

    function ccl_launch_item new_item(bit [7:0] op, int engine);
        ccl_launch_item it = ccl_launch_item::type_id::create($sformatf("op%02h", op));
        it.op = op;
        it.src0 = win(engine, 0) + addr_off; it.src1 = win(engine, 1) + addr_off;
        it.bias_base = win(engine, 2) + addr_off; it.dst = win(engine, 3) + addr_off;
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
        if (!CNM_PRESENT) expect_error[2] = ERR_OP;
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

    // One legal launch on engine e with randomized parameters.
    task run_engine(int e);
        case (e)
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
    endtask

    // Fixed-size launch whose read and write footprints are known, for
    // faults placed in the middle of a command.
    task run_engine_fixed(int e);
        case (e)
            0: scalar_dot(16);
            1: fp_dot(1, 16);
            2: cnm_gemv();
            3: matrix_gemm(16, 32, 16);
            4: sfu_gelu(64);
            5: conv3x3();
            default: kv_write(64);
        endcase
    endtask

    // Fill the operand windows, clear the destination and launch. word=1
    // fills 32-bit values in [lo,hi], otherwise INT8 lanes in [lo,hi].
    task prep_launch(ccl_launch_item it, int e, int unsigned a_bytes, int unsigned b_bytes,
                     int unsigned bias_words, int unsigned dst_bytes, bit word, int lo, int hi,
                     int blo = -64, int bhi = 63);
        if (!no_wait) wait_engine_idle(e);
        if (word) begin
            fill_word(it.src0, a_bytes / 4, lo, hi);
            if (b_bytes != 0) fill_word(it.src1, b_bytes / 4, blo, bhi);
        end else begin
            fill_int8(it.src0, a_bytes, lo, hi);
            if (b_bytes != 0) fill_int8(it.src1, b_bytes, lo, hi);
        end
        if (bias_words != 0) fill_word(it.bias_base, bias_words);
        if (acc_fill == 2) fill_word(it.dst, dst_bytes / 4, -2147483647, 2147483647);
        else if (acc_fill == 1) fill_word(it.dst, dst_bytes / 4, -1000000, 1000000);
        else clear_dst(it.dst, dst_bytes);
        acc_fill = 0;
        finish_launch(it, e);
    endtask

    // Arm the fault in fault_next for this launch (engine idle, operands
    // ready), set the expected error and launch.
    task finish_launch(ccl_launch_item it, int e);
        fault_e f = fault_next;
        bit [31:0] saved_wd = watchdog_next;
        fault_next = F_NONE;
        if ((it.op == 8'h20 || it.op == 8'h21) && !CNM_PRESENT) begin
            expect_error[2] = ERR_OP;
            f = F_NONE;
        end
        case (f)
            F_PROT_RD, F_PROT_WR: begin
                ccl_mem_pkg::eprot_lo[e] = win(e, (f == F_PROT_RD) ? 0 : 3);
                ccl_mem_pkg::eprot_hi[e] = ccl_mem_pkg::eprot_lo[e] + 32'h4000;
                // SPEC 4.2.3 prefix: fault a 16-byte block inside the output
                if (f == F_PROT_WR && out_bytes_hint >= 32 && $urandom_range(1, 0)) begin
                    ccl_mem_pkg::eprot_lo[e] = it.dst + 16 * $urandom_range(out_bytes_hint / 16 - 1, 1);
                    ccl_mem_pkg::eprot_hi[e] = ccl_mem_pkg::eprot_lo[e] + 16;
                end
                ccl_mem_pkg::eprot_en[e] = 1'b1;
                expect_error[e] = fault_code(e, 1'b0);
            end
            F_PARITY: begin
                // tiny commands issue only a couple of reads: fault the first
                ccl_mem_pkg::eparity_skip[e] = (parity_skip_max >= 0) ? $urandom_range(parity_skip_max, 0) :
                                               (it.length >= 8) ? $urandom_range(2, 0) : 0;
                ccl_mem_pkg::eparity_arm[e] = 1'b1;
                expect_error[e] = fault_code(e, 1'b1);
            end
            F_WATCHDOG: begin
                watchdog_next = $urandom_range(3, 1);
                expect_error[e] = ERR_WATCHDOG;
            end
            default: ;
        endcase
        launch_fault_pending = f;
        out_bytes_hint = 0;
        launch(it);
        watchdog_next = saved_wd;
    endtask

    task wait_all_idle();
        for (int e = 0; e < 7; e++) wait_engine_idle(e);
    endtask

    // --- shapes that reach the less common FSM arcs (TP34, err_sweep variant 2)
    // SFU RMSNorm/LayerNorm on the legacy FSM: the destination sits one word
    // below src0, which the stream path rejects. gamma_zero passes src1=0
    // (gamma = 1.0 without reads).
    task sfu_norm_legacy(bit [7:0] op, int unsigned len, bit gamma_zero, bit beta);
        ccl_launch_item it = new_item(op, 4);
        if (!no_wait) wait_engine_idle(4);
        it.length = len; it.k = len; it.aux0 = 4; it.shift = 0; it.activation = 0; it.flags = 8'd0;
        it.bias_enable = (op == 8'h38) && beta;
        it.src0 = it.src0 + 32'h100;
        it.dst = it.src0 - 4;
        fill_word(it.src0 - 4, len + 1, -1024, 1023);
        if (gamma_zero) it.src1 = 32'd0;
        else fill_word(it.src1, len, 0, 32767);
        if (it.bias_enable) fill_word(it.bias_base, len);
        if (fault_next == F_PROT_WR) fault_next = F_PROT_RD;  // dst lies in the src0 window
        finish_launch(it, 4);
    endtask
    // GEMV K-fold (0x52), INT8 K elements; M=1, N>16, no bias selects the
    // B bulk fill with one panel per 16 columns.
    task gemv_kfold(bit [15:0] m, bit [15:0] n, bit [15:0] k, bit bias = 1'b0);
        ccl_launch_item it = new_item(8'h52, 3);
        it.m = m; it.n = n; it.k = k; it.length = k; it.bias_enable = bias;
        it.flags = {7'd0, bias}; it.shift = 0; it.activation = 0;
        prep_launch(it, 3, 16*m*((k+15)/16), k*((n+15)/16)*16, bias ? n : 0, 4*m*n, 0, -8, 7);
    endtask
    // KV_WRITE Matrix-B token append (byte scatter), 16 features, capacity 16.
    task kv_scatter_append();
        ccl_launch_item it = new_item(8'h43, 6);
        if (!no_wait) wait_engine_idle(6);
        it.flags = 8'h01; it.length = 16; it.k = 16;
        it.src0_stride = 32'd16; it.src1_stride = 32'd256;
        it.aux0 = {16'd1, 16'd5};
        fill_word(it.src0, 16);
        fill_word(it.dst, 320, -2147483647, 2147483647);
        parity_skip_max = 2;
        finish_launch(it, 6);
        parity_skip_max = -1;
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
        repeat (launches) run_engine($urandom_range(6, 0));
        for (int e = 0; e < 7; e++) wait_engine_idle(e);
    endtask
endclass

// TP06: SPAD protection faults on every engine. Each launch runs with a
// denied window over its source (read fault) or destination (write fault),
// either the whole window or one 16-byte slot in the middle of the command.
// The engine must complete with its protection code and must not start new
// result writes after the fault.
class ccl_prot_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_prot_seq)
    // bytes each fixed launch reads from src0 and writes from dst
    int unsigned src_bytes[7] = '{64, 32, 16, 256, 256, 16, 256};
    int unsigned dst_bytes[7] = '{4, 4, 64, 'h800, 256, 4, 256};
    function new(string name = "ccl_prot_seq"); super.new(name); endfunction

    task fault_launch(int e, bit write_side, bit mid);
        bit [31:0] base = win(e, write_side ? 3 : 0);
        int unsigned span = write_side ? dst_bytes[e] : src_bytes[e];
        bit [31:0] lo = base, hi = base + 32'h4000;
        if (mid && span > 32) begin
            lo = base + 16 * $urandom_range(span / 16 - 1, span / 32);
            hi = lo + 16;
        end
        wait_engine_idle(e);
        ccl_mem_pkg::prot_lo = lo; ccl_mem_pkg::prot_hi = hi;
        ccl_mem_pkg::prot_enable = 1'b1;
        expect_error[e] = fault_code(e, 1'b0);
        `uvm_info("CCL_PROT", $sformatf("engine %0d %s fault, denied [0x%08h,0x%08h)", e,
            write_side ? "write" : "read", lo, hi), UVM_MEDIUM)
        run_engine_fixed(e);
        wait_engine_idle(e);
        ccl_mem_pkg::prot_enable = 1'b0;
    endtask

    task body();
        for (int e = 0; e < 7; e++) begin
            fault_launch(e, 1'b0, 1'b0);
            fault_launch(e, 1'b1, 1'b0);
            fault_launch(e, 1'b0, 1'b1);
            fault_launch(e, 1'b1, 1'b1);
        end
        // Matrix line write rejected by the SPAD (raw line error)
        wait_engine_idle(3);
        ccl_mem_pkg::line_raw_error = 1'b1;
        expect_error[3] = ERR_PROTECTION;
        matrix_gemm();
        wait_engine_idle(3);
        ccl_mem_pkg::line_raw_error = 1'b0;
    endtask
endclass

// TP07: SPAD parity errors on read responses of one engine at a time, on the
// first read or after a random number of good read lanes.
class ccl_parity_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_parity_seq)
    // read lanes each fixed launch is certain to receive
    int unsigned min_reads[7] = '{16, 16, 1, 32, 64, 9, 64};
    function new(string name = "ccl_parity_seq"); super.new(name); endfunction

    task parity_launch(int e, bit mid);
        wait_engine_idle(e);
        ccl_mem_pkg::parity_engines = 7'(1 << e);
        ccl_mem_pkg::parity_skip = mid ? $urandom_range(min_reads[e] - 1, 0) : 0;
        ccl_mem_pkg::parity_once = 1'b1;
        ccl_mem_pkg::parity_pct = 100;
        expect_error[e] = fault_code(e, 1'b1);
        `uvm_info("CCL_PARITY", $sformatf("engine %0d parity error after %0d good read lanes", e,
            ccl_mem_pkg::parity_skip), UVM_MEDIUM)
        run_engine_fixed(e);
        wait_engine_idle(e);
        ccl_mem_pkg::parity_pct = 0;
        ccl_mem_pkg::parity_skip = 0;
    endtask

    task body();
        for (int e = 0; e < 7; e++) begin
            parity_launch(e, 1'b0);
            repeat (3) parity_launch(e, 1'b1);
        end
    endtask
endclass

// TP08: abort at a random time while one to four engines run. Engines busy
// at the abort must finish with ERR_ABORT and stop starting result writes.
class ccl_abort_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_abort_seq)
    int unsigned rounds = 12;
    int unsigned max_delay = 400;
    function new(string name = "ccl_abort_seq"); super.new(name); endfunction

    task body();
        concurrent = 1'b1;
        repeat (rounds) begin
            int unsigned engines[$];
            int unsigned count = $urandom_range(4, 1);
            for (int e = 0; e < 7; e++) engines.push_back(e);
            engines.shuffle();
            wait_all_idle();
            for (int i = 0; i < count; i++) begin
                if (i == count - 1) begin
                    abort_after_next = $urandom_range(max_delay, 1);
                    `uvm_info("CCL_ABORT_ROUND", $sformatf("%0d engines, abort %0d cycles after the last launch",
                        count, abort_after_next), UVM_MEDIUM)
                end
                run_engine(engines[i]);
            end
            wait_all_idle();
        end
    endtask
endclass

// TP11 + TP12: every remaining cluster opcode with randomized legal
// parameters. With boundary=1 a launch uses edge values: smallest and
// largest sizes of the chosen shape set, full-range INT8 lanes, INT32
// extremes for residual/requant (saturation), shift up to 31 and ReLU6.
class ccl_opcode_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_opcode_seq)
    int unsigned launches = 60;
    int unsigned boundary_pct = 30;
    bit directed = 1'b0;   // one launch from +CCL_OP/+CCL_M/+CCL_N/+CCL_K/+CCL_BIAS/+CCL_SHIFT
    bit [7:0] ops[$] = '{8'h11, 8'h12, 8'h13, 8'h14, 8'h15, 8'h17, 8'h20, 8'h21,
                         8'h31, 8'h52, 8'h53, 8'h32, 8'h33, 8'h34, 8'h36, 8'h38,
                         8'h39, 8'h44};
    function new(string name = "ccl_opcode_seq"); super.new(name); endfunction

    function int engine_of(bit [7:0] op);
        bit [6:0] m = engine_mask(op);
        for (int e = 0; e < 7; e++) if (m[e]) return e;
        return 0;
    endfunction

    task run_op(bit [7:0] op, bit edge_v);
        int e = engine_of(op);
        ccl_launch_item it = new_item(op, e);
        int lo = edge_v ? -128 : -8, hi = edge_v ? 127 : 7;
        int unsigned m, n, k, len;
        it.shift = edge_v ? 5'($urandom_range(31, 0)) : 5'($urandom_range(4, 0));
        it.activation = 2'($urandom_range(2, 0));
        case (op)
            8'h11: begin  // GEMV: m rows of k words
                m = edge_v ? (($urandom_range(1, 0)) ? 1 : 64) : $urandom_range(16, 1);
                k = edge_v ? (($urandom_range(1, 0)) ? 1 : 16) : $urandom_range(8, 1);
                it.m = m; it.k = k; it.length = k; it.bias_enable = $urandom_range(1, 0);
                prep_launch(it, e, 4*k, 4*m*k, m, 4*m, 0, lo, hi);
            end
            8'h12, 8'h13, 8'h14: begin  // scalar GEMM / conv1x1 / conv3x3 (im2col, k=3)
                m = edge_v ? (($urandom_range(1, 0)) ? 1 : 16) : $urandom_range(8, 1);
                n = edge_v ? (($urandom_range(1, 0)) ? 1 : 16) : $urandom_range(8, 1);
                k = (op == 8'h14) ? 3 : (edge_v ? (($urandom_range(1, 0)) ? 1 : 8) : $urandom_range(4, 1));
                it.m = m; it.n = n; it.k = k; it.length = k; it.bias_enable = $urandom_range(1, 0);
                prep_launch(it, e, 4*m*k, 4*n*k, n, 4*m*n, 0, lo, hi);
            end
            8'h15: begin  // depthwise conv3x3: one patch per {pixel, channel}
                m = $urandom_range(edge_v ? 8 : 4, 1); n = $urandom_range(edge_v ? 8 : 4, 1); k = 3;
                it.m = m; it.n = n; it.k = k; it.length = k; it.bias_enable = $urandom_range(1, 0);
                prep_launch(it, e, 4*m*n*k, 4*n*k, n, 4*m*n, 0, lo, hi);
            end
            8'h17: begin  // line-buffer depthwise conv3x3, height x width
                m = edge_v ? (($urandom_range(1, 0)) ? 3 : 8) : $urandom_range(6, 3);
                n = edge_v ? (($urandom_range(1, 0)) ? 3 : 32) : $urandom_range(8, 3);
                it.m = m; it.n = n; it.length = 9; it.k = 9;
                prep_launch(it, e, m*n*4, 64, 0, 4*m*n, 0, lo, hi);
            end
            8'h20: begin  // banked VDOT: k groups of 16 bytes
                k = edge_v ? (($urandom_range(1, 0)) ? 1 : 64) : $urandom_range(8, 1);
                it.k = k; it.length = k; it.activation = 2'($urandom_range(1, 0));
                prep_launch(it, e, 16*k, 16*k, 0, 16, 0, lo, hi);
            end
            8'h21: begin  // CNM GEMV: m rows, length K groups
                m = edge_v ? (($urandom_range(1, 0)) ? 1 : 16) : $urandom_range(16, 1);
                len = edge_v ? (($urandom_range(1, 0)) ? 1 : 16) : $urandom_range(4, 1);
                it.m = m; it.n = 1; it.length = len; it.k = len;
                prep_launch(it, e, 16*len, 16*len*m, 0, 4*m, 0, lo, hi);
            end
            8'h31: begin  // batched GEMM, optional transposes, two instances
                it.m = 4; it.n = 4; it.k = 1; it.length = 1;
                it.flags = 8'(2 * $urandom_range(3, 0)); it.aux0 = 32'd1;
                it.src0_stride = 32'd16; it.src1_stride = 32'd16; it.dst_stride = 32'd64;
                it.instance_count = 2;
                if ($urandom_range(2, 0) == 0) begin  // accumulate epilogue (SPEC CAP2[9])
                    it.flags[7] = 1'b1; acc_fill = edge_v ? 2 : 1;
                end
                prep_launch(it, e, 'h400, 'h400, 0, 'h400, 0, lo, hi);
            end
            8'h52: begin  // GEMV K-fold
                m = edge_v ? (($urandom_range(1, 0)) ? 1 : 16) : $urandom_range(16, 1);
                n = edge_v ? (($urandom_range(1, 0)) ? 1 : 32) : $urandom_range(16, 1);
                k = edge_v ? (($urandom_range(1, 0)) ? 1 : 128) : 16 * $urandom_range(4, 1);
                it.bias_enable = $urandom_range(1, 0);
                if (directed) begin
                    int unsigned v;
                    if ($value$plusargs("CCL_M=%d", v)) m = v;
                    if ($value$plusargs("CCL_N=%d", v)) n = v;
                    if ($value$plusargs("CCL_K=%d", v)) k = v;
                    if ($value$plusargs("CCL_BIAS=%d", v)) it.bias_enable = v;
                    if ($value$plusargs("CCL_SHIFT=%d", v)) it.shift = v;
                    if ($value$plusargs("CCL_ACT=%d", v)) it.activation = v;
                end
                it.m = m; it.n = n; it.k = k; it.length = k;
                it.flags = {7'd0, it.bias_enable};
                prep_launch(it, e, 16*m*((k+15)/16), k*((n+15)/16)*16, n, 4*m*n, 0, lo, hi);
            end
            8'h53: begin  // fused requant GEMM (packed INT8 tile output)
                it.m = 16; it.n = 16 * $urandom_range(2, 1); it.k = 4 * $urandom_range(4, 1);
                it.length = it.k;
                prep_launch(it, e, 'h1000, 'h1000, 0, 'h1000, 0, lo, hi);
            end
            8'h32, 8'h39: begin  // softmax / causal softmax, Q8.8 log2 scores
                len = edge_v ? (($urandom_range(1, 0)) ? 1 : 256) : $urandom_range(64, 1);
                it.length = len; it.k = len;
                if (op == 8'h39) it.aux0 = $urandom_range(len - 1, 0);
                out_bytes_hint = 4 * len;
                prep_launch(it, e, 4*len, 0, 0, 4*len, 1, -2048, 2047);
            end
            8'h33, 8'h38: begin  // RMSNorm / LayerNorm, gamma at src1, beta at bias
                len = edge_v ? (($urandom_range(1, 0)) ? 1 : 256) : $urandom_range(64, 1);
                it.length = len; it.k = len; it.aux0 = $urandom_range(16, 0);
                it.bias_enable = (op == 8'h38) ? $urandom_range(1, 0) : 1'b0;
                prep_launch(it, e, 4*len, 4*len, it.bias_enable ? len : 0, 4*len, 1,
                            edge_v ? -32768 : -1024, edge_v ? 32767 : 1023, 0, 32767);
            end
            8'h34: begin  // residual add, saturating
                len = $urandom_range(64, 1);
                // SFU contract: y = sat32((x + y) >>> shift)
                it.length = len; it.k = len; it.shift = 5'($urandom_range(edge_v ? 31 : 4, 0));
                out_bytes_hint = 4 * len;
                if (edge_v) prep_launch(it, e, 4*len, 4*len, 0, 4*len, 1,
                                        32'h4000_0000, 32'h7fff_ffff, 32'h4000_0000, 32'h7fff_ffff);
                else prep_launch(it, e, 4*len, 4*len, 0, 4*len, 1, -100000, 100000, -100000, 100000);
            end
            8'h36: begin  // requant to INT8, saturating
                len = $urandom_range(64, 1);
                it.length = len; it.k = len; it.flags = 8'd0;
                it.shift = 5'($urandom_range(edge_v ? 31 : 8, 0));
                out_bytes_hint = 4 * len;
                prep_launch(it, e, 4*len, 0, 0, 4*len, 1, edge_v ? -2147483647 : -40000,
                            edge_v ? 2147483647 : 40000);
            end
            8'h44: begin  // KV cache read
                len = 4 * $urandom_range(edge_v ? 64 : 16, 1);
                it.length = len; it.k = len; it.src1 = 32'd0;
                it.aux0 = {16'($urandom_range(3, 0)), 16'($urandom_range(3, 0))};
                it.src0_stride = 32'd16; it.src1_stride = 32'd64;
                prep_launch(it, e, 4*len + 512, 0, 0, 4*len, 1, -100000, 100000);
            end
            8'h10: begin  // INT8 VDOT
                k = edge_v ? (($urandom_range(1, 0)) ? 1 : 256) : $urandom_range(64, 1);
                it.length = k; it.k = k;
                prep_launch(it, e, 4*k, 4*k, 0, 64, 0, lo, hi);
            end
            8'h50, 8'h51: begin  // BF16 / FP16 dot to FP32
                len = edge_v ? (($urandom_range(1, 0)) ? 1 : 512) : $urandom_range(64, 1);
                it.length = len; it.k = len; it.m = 1; it.n = 1;
                if (!no_wait) wait_engine_idle(e);
                fill_half(it.src0, (len + 1) / 2, op == 8'h51);
                fill_half(it.src1, (len + 1) / 2, op == 8'h51);
                clear_dst(it.dst, 64);
                finish_launch(it, e);
            end
            8'h30: begin  // tensor GEMM, shapes of the random test
                case ($urandom_range(3, 0))
                    0: begin it.m = 16; it.n = 32; it.k = 16; end
                    1: begin it.m = 16; it.n = 16; it.k = 16; end
                    2: begin it.m = 16; it.n = 32; it.k = 64; end
                    default: begin it.m = 32; it.n = 32; it.k = 16; end
                endcase
                it.length = it.k; it.bias_enable = $urandom_range(1, 0);
                if ($urandom_range(2, 0) == 0) begin  // accumulate epilogue (SPEC CAP2[9])
                    it.flags[7] = 1'b1; acc_fill = edge_v ? 2 : 1;
                end
                prep_launch(it, e, 'h4000, 'h4000, it.bias_enable ? 256 : 0, 'h1000, 0, lo, hi);
            end
            8'h35, 8'h37: begin  // GELU / SiLU Q8.8
                len = edge_v ? (($urandom_range(1, 0)) ? 1 : 512) : 4 * $urandom_range(64, 1);
                it.length = len; it.k = len; it.shift = 0;
                out_bytes_hint = 4 * len;
                prep_launch(it, e, 4*len, 0, 0, 4*len, 1, edge_v ? -32768 : -512, edge_v ? 32767 : 511);
            end
            8'h16: begin  // conv3x3 line buffer
                m = edge_v ? (($urandom_range(1, 0)) ? 3 : 8) : $urandom_range(5, 3);
                n = edge_v ? (($urandom_range(1, 0)) ? 3 : 32) : $urandom_range(8, 3);
                it.m = m; it.n = n; it.length = 9; it.k = 9;
                prep_launch(it, e, 4*m*n, 64, 0, 4*m*n, 0, lo, hi);
            end
            8'h43: begin  // KV write
                len = 4 * $urandom_range(edge_v ? 64 : 16, 1);
                it.length = len; it.k = len; it.src1 = 32'd0;
                it.aux0 = {16'($urandom_range(3, 0)), 16'($urandom_range(3, 0))};
                it.src0_stride = 32'd16; it.src1_stride = 32'd64;
                prep_launch(it, e, 4*len, 0, 0, 4*len + 512, 1, -100000, 100000);
            end
            default: `uvm_fatal("CCL_SEQ", $sformatf("no launch recipe for op 0x%02h", op))
        endcase
    endtask

    task body();
        if (directed) begin
            bit [7:0] op = 8'h52;
            void'($value$plusargs("CCL_OP=%h", op));
            run_op(op, 1'b0);
            wait_all_idle();
            return;
        end
        repeat (launches) run_op(ops[$urandom_range(ops.size() - 1, 0)],
                                 $urandom_range(99, 0) < boundary_pct);
        // every opcode at least once, normal and boundary
        foreach (ops[i]) begin run_op(ops[i], 1'b0); run_op(ops[i], 1'b1); end
        wait_all_idle();
    endtask
endclass

// TP09: a watchdog limit far below the command length on every engine must
// end the command with ERR_WATCHDOG; a generous limit must not fire.
class ccl_watchdog_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_watchdog_seq)
    function new(string name = "ccl_watchdog_seq"); super.new(name); endfunction
    task body();
        for (int round = 0; round < 3; round++)
            for (int e = 0; e < 7; e++) begin
                if (e == 2 && !CNM_PRESENT) continue;
                wait_engine_idle(e);
                watchdog_next = $urandom_range(20, 4);
                expect_error[e] = ERR_WATCHDOG;
                run_engine_fixed(e);
                wait_engine_idle(e);
                watchdog_next = 32'd1_000_000;   // generous: must not fire
                run_engine_fixed(e);
                wait_engine_idle(e);
                watchdog_next = 0;
            end
    endtask
endclass

// TP10: reset while one to four engines run, at a random time. In-flight
// launches are dropped; engines must be idle during reset and work again.
class ccl_reset_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_reset_seq)
    int unsigned rounds = 10;
    function new(string name = "ccl_reset_seq"); super.new(name); endfunction

    task body();
        concurrent = 1'b1;
        repeat (rounds) begin
            int unsigned engines[$];
            int unsigned count = $urandom_range(4, 1);
            for (int e = 0; e < 7; e++) engines.push_back(e);
            engines.shuffle();
            wait_all_idle();
            for (int i = 0; i < count; i++) begin
                if (i == count - 1) reset_after_next = $urandom_range(400, 1);
                run_engine(engines[i]);
            end
            wait_all_idle();
        end
    endtask
endclass

// Every cluster opcode (26).
class ccl_all_ops;
    static bit [7:0] ops[$] = '{8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15, 8'h16, 8'h17,
                                8'h20, 8'h21, 8'h30, 8'h31, 8'h52, 8'h53, 8'h32, 8'h33,
                                8'h34, 8'h35, 8'h36, 8'h37, 8'h38, 8'h39, 8'h43, 8'h44,
                                8'h50, 8'h51};
endclass

// TP17: the main constrained-random vehicle. Concurrent launches of every
// opcode with normal or boundary parameters; each launch independently gets
// no fault (70%) or a protection fault on its source or destination, a parity
// error or a watchdog expiry; some launches are followed by an abort or a
// reset at a random time. The test varies SPAD back-pressure in phases (TP18).
class ccl_mixed_seq extends ccl_opcode_seq;
    `uvm_object_utils(ccl_mixed_seq)
    int unsigned mixed_launches = 150;
    int unsigned abort_pct = 4, reset_pct = 2;
    function new(string name = "ccl_mixed_seq"); super.new(name); endfunction

    function fault_e pick_fault();
        int unsigned r = $urandom_range(99, 0);
        if (r < 70) return F_NONE;
        if (r < 78) return F_PROT_RD;
        if (r < 86) return F_PROT_WR;
        if (r < 94) return F_PARITY;
        return F_WATCHDOG;
    endfunction

    task body();
        concurrent = 1'b1;
        repeat (mixed_launches) begin
            bit [7:0] op = ccl_all_ops::ops[$urandom_range(ccl_all_ops::ops.size() - 1, 0)];
            int unsigned r = $urandom_range(99, 0);
            fault_next = pick_fault();
            if (r < abort_pct) abort_after_next = $urandom_range(300, 1);
            else if (r < abort_pct + reset_pct) reset_after_next = $urandom_range(300, 1);
            run_op(op, $urandom_range(99, 0) < 25);
        end
        wait_all_idle();
    endtask
endclass

// TP19: back-to-back launches on one engine. The second command's operands
// are prepared at +0x2000 while the first runs; the driver launches it the
// cycle after the engine drops busy.
class ccl_b2b_seq extends ccl_opcode_seq;
    `uvm_object_utils(ccl_b2b_seq)
    bit [7:0] b2b_ops[$] = '{8'h10, 8'h12, 8'h50, 8'h51, 8'h20, 8'h21, 8'h31, 8'h52, 8'h53,
                             8'h32, 8'h34, 8'h36, 8'h37, 8'h16, 8'h17, 8'h43, 8'h44};
    function new(string name = "ccl_b2b_seq"); super.new(name); endfunction
    task body();
        concurrent = 1'b1;
        repeat (3) foreach (b2b_ops[i]) begin
            bit [7:0] op2 = b2b_ops[$urandom_range(b2b_ops.size() - 1, 0)];
            // the second command must run on the same engine
            while (engine_mask(op2) != engine_mask(b2b_ops[i]))
                op2 = b2b_ops[$urandom_range(b2b_ops.size() - 1, 0)];
            addr_off = 0; no_wait = 1'b0;
            run_op(b2b_ops[i], 1'b0);
            addr_off = 32'h2000; no_wait = 1'b1;
            run_op(op2, 1'b0);
            addr_off = 0; no_wait = 1'b0;
        end
        wait_all_idle();
    endtask
endclass

// TP20: SPAD address boundaries. Operands placed in the last bytes of the
// scratchpad must work; a source that runs past the end must fail with the
// engine's protection code.
class ccl_boundary_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_boundary_seq)
    function new(string name = "ccl_boundary_seq"); super.new(name); endfunction

    task top_launch(bit [7:0] op, int e, bit past_end);
        ccl_launch_item it = new_item(op, e);
        bit [31:0] top = ccl_mem_pkg::spad_bytes;
        wait_engine_idle(e);
        case (op)
            8'h10: begin it.length = 16; it.k = 16;
                   it.src0 = top - 64 + (past_end ? 32 : 0); it.src1 = top - 128;
                   fill_int8(top - 128, 128); end
            8'h35: begin it.length = 32; it.k = 32;
                   it.src0 = top - 128 + (past_end ? 64 : 0);
                   fill_word(top - 128, 32, -512, 511); end
            8'h43: begin it.length = 16; it.k = 16; it.src1 = 0;
                   it.aux0 = 0; it.src0_stride = 16; it.src1_stride = 64;
                   it.src0 = top - 64 + (past_end ? 32 : 0);
                   fill_word(top - 64, 16); end
            8'h20: begin it.length = 2; it.k = 2;
                   it.src0 = top - 32 + (past_end ? 16 : 0); it.src1 = top - 64;
                   fill_int8(top - 64, 64); end
            8'h30: begin it.m = 16; it.n = 16; it.k = 16; it.length = 16;
                   it.src0 = past_end ? top - 'h80 : top - 'h400; it.src1 = top - 'h800;
                   fill_int8(top - 'h800, 'h800); end
        endcase
        clear_dst(it.dst, 'h400);
        if (past_end) expect_error[e] = fault_code(e, 1'b0);
        if (op == 8'h20 && !CNM_PRESENT) expect_error[2] = ERR_OP;
        launch(it);
        wait_engine_idle(e);
    endtask

    task body();
        bit [7:0] ops[5] = '{8'h10, 8'h35, 8'h43, 8'h20, 8'h30};
        int engs[5] = '{0, 4, 6, 2, 3};
        foreach (ops[i]) begin
            top_launch(ops[i], engs[i], 1'b0);
            top_launch(ops[i], engs[i], 1'b1);
        end
    endtask
endclass

// TP21: illegal configurations. Every engine must reject a zero size, a
// misaligned source and a misaligned destination with ERR_CONFIG before it
// writes anything, and then run normally.
class ccl_config_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_config_seq)
    function new(string name = "ccl_config_seq"); super.new(name); endfunction

    task bad_launch(bit [7:0] op, int e, int kind);
        ccl_launch_item it = new_item(op, e);
        wait_engine_idle(e);
        it.length = 16; it.k = 16; it.m = 16; it.n = 16;
        if (op == 8'h16 || op == 8'h17) begin it.m = 4; it.n = 4; it.length = 9; it.k = 9; end
        if (op == 8'h43) begin it.src1 = 0; it.aux0 = 0; it.src0_stride = 16; it.src1_stride = 64; end
        fill_int8(it.src0, 'h400); fill_int8(it.src1, 'h400); clear_dst(it.dst, 'h400);
        case (kind)
            0: begin  // zero size
                   it.length = 0; it.k = 0; it.m = 0; it.n = 0;
               end
            1: it.src0 = it.src0 + 2;   // misaligned source
            2: it.dst = it.dst + 2;     // misaligned destination
            3: begin  // engine-specific illegal field
                   case (op)
                       8'h16, 8'h17: it.m = 2;            // height < 3
                       8'h43:        it.flags = 8'h80;    // unsupported flags
                       8'h52:        it.n = 20;           // wide N must be a multiple of 16
                       8'h35:        it.flags = 8'h10;    // pack without LUT mode
                       8'h12, 8'h30: it.n = 0;            // zero output width
                       default:      it.length = 0;
                   endcase
               end
        endcase
        expect_error[e] = (!CNM_PRESENT && e == 2) ? ERR_OP : ERR_CONFIG;
        launch_fault_pending = F_CONFIG;
        // Conv does not check alignment at launch; the scratchpad rejects the
        // first misaligned access (SPEC: misaligned SPAD access must error)
        if (e == 5 && (kind == 1 || kind == 2)) begin
            expect_error[e] = fault_code(e, 1'b0);
            launch_fault_pending = (kind == 1) ? F_PROT_RD : F_PROT_WR;
        end
        launch(it);
        wait_engine_idle(e);
    endtask

    task body();
        bit [7:0] ops[$] = '{8'h10, 8'h12, 8'h50, 8'h21, 8'h30, 8'h52, 8'h35, 8'h34, 8'h16, 8'h43};
        foreach (ops[i]) begin
            int e = 0;
            bit [6:0] m = engine_mask(ops[i]);
            for (int j = 0; j < 7; j++) if (m[j]) e = j;
            for (int kind = 0; kind < 4; kind++) bad_launch(ops[i], e, kind);
        end
    endtask
endclass

// TP22: the SFU legacy FSM. The stream fast path takes most SFU commands; it
// rejects rows longer than its caches (softmax > 256, LayerNorm/RMSNorm >
// 1024) and destinations that partly overlap a source. Those commands run on
// the legacy state machine, with the same fault mix as TP17. Overlapping
// destinations sit one word below the source, so each element is written
// after it was read and the snapshot-based golden model still applies.
class ccl_sfu_legacy_seq extends ccl_mixed_seq;
    `uvm_object_utils(ccl_sfu_legacy_seq)
    int unsigned legacy_launches = 80;
    bit [7:0] legacy_ops[$] = '{8'h32, 8'h39, 8'h33, 8'h38, 8'h34, 8'h35, 8'h36, 8'h37};
    function new(string name = "ccl_sfu_legacy_seq"); super.new(name); endfunction

    // Overlapping destination below src0 (or src1 for residual).
    task alias_launch(ccl_launch_item it, int unsigned len, bit two_src, bit dst_on_src1,
                      int lo, int hi);
        int e = 4;
        wait_engine_idle(e);
        it.src0 = it.src0 + 32'h100;
        it.src1 = it.src1 + 32'h100;
        it.dst = (two_src && dst_on_src1) ? it.src1 - 4 : it.src0 - 4;
        fill_word(it.src0 - 4, len + 1, lo, hi);
        if (two_src) fill_word(it.src1 - 4, len + 1, lo, hi);
        // both operands live in the source windows, so a destination fault
        // is a source-window fault for these shapes
        if (fault_next == F_PROT_WR) fault_next = F_PROT_RD;
        finish_launch(it, e);
    endtask

    task run_legacy(bit [7:0] op);
        int e = 4;
        ccl_launch_item it = new_item(op, e);
        int unsigned len;
        it.shift = 0; it.activation = 0; it.flags = 8'd0;
        case (op)
            8'h32, 8'h39: begin  // longer than the stream softmax row
                len = $urandom_range(320, 257);
                it.length = len; it.k = len;
                if (op == 8'h39) it.aux0 = $urandom_range(len - 1, 0);
                prep_launch(it, e, 4*len, 0, 0, 4*len, 1, -2048, 2047);
            end
            8'h33, 8'h38: begin  // longer than the stream row cache, or short RMSNorm
                len = ($urandom_range(2, 0) == 0) ? $urandom_range(64, 1) : $urandom_range(1100, 1025);
                it.length = len; it.k = len; it.aux0 = $urandom_range(16, 0);
                it.bias_enable = (op == 8'h38) ? $urandom_range(1, 0) : 1'b0;
                prep_launch(it, e, 4*len, 4*len, it.bias_enable ? len : 0, 4*len, 1,
                            -1024, 1023, 0, 32767);
            end
            8'h34: begin  // residual add, destination overlapping one source
                len = $urandom_range(64, 1);
                it.length = len; it.k = len;
                alias_launch(it, len, 1'b1, $urandom_range(1, 0), -100000, 100000);
            end
            8'h35, 8'h37: begin  // GELU / SiLU, overlapping destination
                len = $urandom_range(64, 1);
                it.length = len; it.k = len;
                alias_launch(it, len, 1'b0, 1'b0, -512, 511);
            end
            default: begin  // 0x36 requant, overlapping destination
                len = $urandom_range(64, 1);
                it.length = len; it.k = len; it.shift = 5'($urandom_range(8, 0));
                alias_launch(it, len, 1'b0, 1'b0, -40000, 40000);
            end
        endcase
    endtask

    task body();
        concurrent = 1'b1;
        repeat (legacy_launches) begin
            int unsigned r = $urandom_range(99, 0);
            fault_next = pick_fault();
            if (r < abort_pct) abort_after_next = $urandom_range(600, 1);
            run_legacy(legacy_ops[$urandom_range(legacy_ops.size() - 1, 0)]);
            // keep other engines competing for the SPAD now and then
            if ($urandom_range(3, 0) == 0) begin
                fault_next = F_NONE;
                begin
                    int others[6] = '{0, 1, 2, 3, 5, 6};
                    run_engine(others[$urandom_range(5, 0)]);
                end
            end
        end
        wait_all_idle();
    endtask
endclass

// TP23: KV_WRITE append modes on engine 6: Matrix-B token append
// (flags=8'h01, SPEC) and QK-compatible append (flags=8'h02, research RTL
// contract), over every legal length/capacity and random head/token, with
// the TP17 fault mix; one launch in five carries an illegal geometry or flag
// value and must fail with ERR_CONFIG before writing.
class ccl_kv_append_seq extends ccl_mixed_seq;
    `uvm_object_utils(ccl_kv_append_seq)
    int unsigned append_launches = 80;
    function new(string name = "ccl_kv_append_seq"); super.new(name); endfunction

    task append_launch(bit bad);
        int e = 6;
        ccl_launch_item it = new_item(8'h43, e);
        int unsigned len = 4 * $urandom_range(4, 1);
        int unsigned cap = 4 * $urandom_range(4, 1);
        int unsigned head = $urandom_range(3, 0);
        int unsigned tok = $urandom_range(cap - 1, 0);
        wait_engine_idle(e);
        it.flags = $urandom_range(1, 0) ? 8'h01 : 8'h02;
        it.length = len; it.k = len;
        it.src0_stride = 32'd16;
        it.src1_stride = cap * len;
        it.aux0 = {16'(head), 16'(tok)};
        if (bad) begin
            case ($urandom_range(5, 0))
                0: it.length = len + 2;                    // not a multiple of four
                1: it.length = 20;                         // more than 16 features
                2: it.aux0[15:0] = 16'(cap + $urandom_range(3, 0));  // token past capacity
                3: it.src0_stride = 32'd32;                // Matrix-A K-group stride must be 16
                4: it.src1_stride = cap * len + 4;         // span not capacity x length
                default: it.flags = 8'h03;                 // undefined flag value
            endcase
        end
        fill_word(it.src0, 4 * 4);
        fill_word(it.dst, (4 * cap * 16) / 4 + 64, -2147483647, 2147483647);
        if (bad) begin
            expect_error[e] = ERR_CONFIG;
            launch_fault_pending = F_CONFIG;
            launch(it);
        end else begin
            // QK append reads only length/4 source words
            parity_skip_max = (it.flags == 8'h02) ? (len / 4 - 1) : 2;
            finish_launch(it, e);
            parity_skip_max = -1;
        end
    endtask

    task body();
        concurrent = 1'b1;
        repeat (append_launches) begin
            int unsigned r = $urandom_range(99, 0);
            fault_next = pick_fault();
            if (r < abort_pct) abort_after_next = $urandom_range(60, 1);
            append_launch($urandom_range(4, 0) == 0);
            if ($urandom_range(3, 0) == 0) begin
                int others[6] = '{0, 1, 2, 3, 4, 5};
                fault_next = F_NONE;
                run_engine(others[$urandom_range(5, 0)]);
            end
        end
        wait_all_idle();
    endtask
endclass

// TP24: FP16/BF16 dot (engine 1) with IEEE special and range-edge operands:
// NaN, +/-Inf, signed zero, subnormals, and exponents near both ends so that
// products overflow to Inf or underflow into FP32 subnormals or zero.
class ccl_fp_special_seq extends ccl_mixed_seq;
    `uvm_object_utils(ccl_fp_special_seq)
    int unsigned fp_launches = 120;
    function new(string name = "ccl_fp_special_seq"); super.new(name); endfunction

    function bit [15:0] special_half(bit fp16);
        int unsigned r = $urandom_range(99, 0);
        bit s = $urandom;
        if (fp16) begin
            if (r < 8)  return {s, 5'h1f, 10'($urandom_range(1023, 1))};      // NaN
            if (r < 16) return {s, 5'h1f, 10'd0};                              // Inf
            if (r < 24) return {s, 15'd0};                                     // zero
            if (r < 40) return {s, 5'h00, 10'($urandom_range(1023, 1))};      // subnormal
            if (r < 60) return {s, 5'($urandom_range(30, 27)), 10'($urandom)}; // large
            if (r < 80) return {s, 5'($urandom_range(3, 1)), 10'($urandom)};   // tiny
            return {s, 5'($urandom_range(16, 13)), 10'($urandom)};
        end else begin
            if (r < 8)  return {s, 8'hff, 7'($urandom_range(127, 1))};
            if (r < 16) return {s, 8'hff, 7'd0};
            if (r < 24) return {s, 15'd0};
            if (r < 40) return {s, 8'h00, 7'($urandom_range(127, 1))};
            if (r < 60) return {s, 8'($urandom_range(254, 190)), 7'($urandom)};
            if (r < 80) return {s, 8'($urandom_range(66, 1)), 7'($urandom)};
            return {s, 8'($urandom_range(130, 124)), 7'($urandom)};
        end
    endfunction

    task fp_launch(bit fp16, bit specials_only);
        int e = 1;
        ccl_launch_item it = new_item(fp16 ? 8'h51 : 8'h50, e);
        int unsigned len = ($urandom_range(3, 0) == 0) ? $urandom_range(4, 1) : $urandom_range(64, 1);
        it.length = len; it.k = len; it.m = 1; it.n = 1;
        wait_engine_idle(e);
        for (int unsigned i = 0; i < (len + 1) / 2; i++) begin
            ccl_mem_pkg::write_word(it.src0 + 4*i, {special_half(fp16), special_half(fp16)});
            ccl_mem_pkg::write_word(it.src1 + 4*i, {special_half(fp16), special_half(fp16)});
        end
        clear_dst(it.dst, 64);
        if (specials_only) fault_next = F_NONE;
        finish_launch(it, e);
    endtask

    task body();
        concurrent = 1'b1;
        repeat (fp_launches) begin
            fault_next = ($urandom_range(4, 0) == 0) ? pick_fault() : F_NONE;
            fp_launch($urandom_range(1, 0), 1'b0);
        end
        wait_all_idle();
    endtask
endclass

// TP26: watchdog sweep over the SFU legacy state machine. Short row
// operations with a destination one word below a source take the legacy
// path (writes happen only in the last pass, after every read of that word).
// With fixed SPAD timing the command length is measured once, then the same
// command is relaunched with every watchdog limit below that length, so the
// watchdog expires once in every state the command passes through.
class ccl_sfu_wd_sweep_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_sfu_wd_sweep_seq)
    function new(string name = "ccl_sfu_wd_sweep_seq"); super.new(name); endfunction

    function ccl_launch_item build(bit [7:0] op, int unsigned len, bit beta, int unsigned aux);
        ccl_launch_item it = new_item(op, 4);
        it.length = len; it.k = len; it.aux0 = aux;
        it.src0 = it.src0 + 32'h100; it.src1 = it.src1 + 32'h100;
        it.bias_base = it.bias_base + 32'h100;
        it.bias_enable = beta;
        it.dst = (op == 8'h33 || op == 8'h38) && aux[0] ? it.src1 - 4 : it.src0 - 4;
        return it;
    endfunction

    task fill(ccl_launch_item it, bit [7:0] op);
        int unsigned len = it.length;
        case (op)
            8'h32, 8'h39: fill_word(it.src0 - 4, len + 1, -2048, 2047);
            8'h33, 8'h38: begin
                fill_word(it.src0 - 4, len + 1, -1024, 1023);
                fill_word(it.src1 - 4, len + 1, 0, 32767);
                if (it.bias_enable) fill_word(it.bias_base, len);
            end
            default: begin
                fill_word(it.src0 - 4, len + 1, -100000, 100000);
                fill_word(it.src1 - 4, len + 1, -100000, 100000);
            end
        endcase
    endtask

    // the operands are saved once and restored before every relaunch, so
    // every run sees the same data and takes the same number of cycles
    bit [7:0] saved[longint unsigned];
    task save_window();
        saved.delete();
        for (longint unsigned a = 32'h40000; a < 32'h4c000; a++)
            if (ccl_mem_pkg::mem.exists(a)) saved[a] = ccl_mem_pkg::mem[a];
    endtask
    task restore_window();
        foreach (saved[a]) ccl_mem_pkg::mem[a] = saved[a];
    endtask

    task sweep(bit [7:0] op, int unsigned len, bit beta, int unsigned aux);
        ccl_launch_item it;
        longint unsigned t0;
        int unsigned dur;
        wait_engine_idle(4);
        it = build(op, len, beta, aux); fill(it, op);
        save_window();
        t0 = ccl_mem_pkg::edge_count;
        launch(it);
        wait_engine_idle(4);
        dur = int'(ccl_mem_pkg::edge_count - t0);
        `uvm_info("CCL_WD_SWEEP", $sformatf("op=0x%02h len=%0d beta=%0d: %0d cycles", op, len, beta, dur), UVM_LOW)
        for (int unsigned w = 1; w + 8 < dur; w++) begin
            it = build(op, len, beta, aux); restore_window();
            watchdog_next = w;
            expect_error[4] = ERR_WATCHDOG;
            launch_fault_pending = F_WATCHDOG;
            launch(it);
            watchdog_next = 0;
            wait_engine_idle(4);
        end
    endtask

    task body();
        int unsigned rp = ccl_mem_pkg::ready_pct, lmin = ccl_mem_pkg::lat_min, lmax = ccl_mem_pkg::lat_max;
        concurrent = 1'b0;
        ccl_mem_pkg::ready_pct = 100; ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = 2;
        sweep(8'h33, 3, 1'b0, 32'd4);        // RMSNorm, dst over x
        sweep(8'h33, 2, 1'b0, 32'd5);        // RMSNorm, dst over gamma
        sweep(8'h38, 3, 1'b1, 32'd4);        // LayerNorm with beta, dst over x
        sweep(8'h38, 2, 1'b0, 32'd5);        // LayerNorm, dst over gamma
        sweep(8'h32, 3, 1'b0, 32'd0);        // softmax
        sweep(8'h39, 3, 1'b0, 32'd1);        // causal softmax, query index 1
        sweep(8'h34, 2, 1'b0, 32'd0);        // residual (two sources)
        ccl_mem_pkg::ready_pct = rp; ccl_mem_pkg::lat_min = lmin; ccl_mem_pkg::lat_max = lmax;
    endtask
endclass

// TP27: SFU INT8-output modes (SPEC section 4, Round 35). REQUANT 0x36 with
// linear packing (flags[4], including partial last words), Matrix-A tile
// packing (flags[5]) and round-to-nearest (flags[7]); GELU 0x35 with the
// programmable LUT (flags[7]) and the same packings; shifts 0..31. One launch
// in four is an illegal combination the SPEC requires to fail with
// ERR_CONFIG: tile without pack, tile shape/length mismatch, pack on 0x35
// without the LUT bit, a misaligned or destination-overlapping LUT, and a
// flags[7] destination that partly overlaps src0. The fault mix of TP17 is
// applied to the legal launches.
class ccl_sfu_mode_seq extends ccl_mixed_seq;
    `uvm_object_utils(ccl_sfu_mode_seq)
    int unsigned mode_launches = 120;
    function new(string name = "ccl_sfu_mode_seq"); super.new(name); endfunction

    task mode_launch();
        int e = 4;
        bit [7:0] op = $urandom_range(1, 0) ? 8'h36 : 8'h35;
        ccl_launch_item it = new_item(op, e);
        bit bad = ($urandom_range(3, 0) == 0);
        bit lut = (op == 8'h35) || $urandom_range(1, 0);   // flags[7]
        bit pack = $urandom_range(1, 0);
        bit tile = pack && ($urandom_range(2, 0) == 0);
        int unsigned m = 4 * $urandom_range(4, 1), n = 4 * $urandom_range(4, 1);
        int unsigned len = tile ? m * n : (($urandom_range(3, 0) == 0) ? $urandom_range(4, 1) : $urandom_range(64, 1));
        wait_engine_idle(e);
        it.length = len; it.k = len; it.m = m; it.n = n;
        it.shift = 5'(($urandom_range(3, 0) == 0) ? $urandom_range(31, 0) : $urandom_range(12, 0));
        it.flags = {lut, 1'b0, tile, pack, 4'd0};
        if (bad) begin
            case ($urandom_range(5, 0))
                0: begin it.flags[5] = 1'b1; it.flags[4] = 1'b0; end            // tile without pack
                1: begin it.flags[5:4] = 2'b11; it.m = m; it.n = n;             // tile length mismatch
                         it.length = m * n + 4; it.k = it.length; end
                2: begin it.flags[5:4] = 2'b11; it.n = 6; it.length = it.m * 6; it.k = it.length; end
                3: begin op = 8'h35; it.op = op; it.flags[7] = 1'b0; it.flags[4] = 1'b1; end  // pack without LUT
                4: begin it.flags[7] = 1'b1;                                     // dst partly over src0
                         it.dst = it.src0 + 4 * $urandom_range(it.length > 1 ? it.length - 1 : 1, 1); end
                default: begin op = 8'h35; it.op = op; it.flags[7] = 1'b1;       // LUT over dst
                         it.src1 = it.dst + 4 * $urandom_range(3, 0); end
            endcase
            len = it.length;
        end
        fill_word(it.src0, len, -40000, 40000);
        if (it.op == 8'h35 && it.flags[7]) fill_int8(it.src1, 256, -128, 127);
        if (!(bad && it.dst < it.src0 + 4 * len && it.dst >= it.src0)) clear_dst(it.dst, 4 * len);
        if (bad) begin
            launch_fault_pending = F_CONFIG;
            launch(it);
        end else
            finish_launch(it, e);
    endtask

    task body();
        concurrent = 1'b1;
        repeat (mode_launches) begin
            fault_next = ($urandom_range(4, 0) == 0) ? pick_fault() : F_NONE;
            mode_launch();
        end
        wait_all_idle();
    endtask
endclass

// TP28: same-cycle Abort x Watchdog priority (SPEC v1.4 4.2.2). Every engine
// runs a fixed command with watchdog limits W in {6, 11, 20} and an abort
// pulse swept over W-6..W+6 cycles after launch, so that for some launches
// the abort lands in the cycle the watchdog expires. The scoreboard accepts
// either code (aborted launch with a forced watchdog); the tb-level monitor
// checks the coincident launches against the frozen priority.
class ccl_prio_sweep_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_prio_sweep_seq)
    function new(string name = "ccl_prio_sweep_seq"); super.new(name); endfunction
    task body();
        int ws[3] = '{6, 11, 20};
        concurrent = 1'b0;
        for (int e = 0; e < 7; e++) begin
            if (e == 2 && !CNM_PRESENT) continue;
            foreach (ws[i]) for (int a = ws[i] - 6; a <= ws[i] + 6; a++) begin
                wait_engine_idle(e);
                watchdog_next = ws[i];
                abort_after_next = (a < 1) ? 1 : a;
                expect_error[e] = ERR_WATCHDOG;
                launch_fault_pending = F_WATCHDOG;
                run_engine_fixed(e);
                watchdog_next = 0;
                wait_engine_idle(e);
            end
        end
    endtask
endclass

// TP29: SPEC boundary cases not reached by random stimulus.
//  - Mixed FP odd length (REQ-CL-026): the unused upper half of the last
//    word holds NaN in both operands; it must not take part.
//  - KV address arithmetic (REQ-CL-025, SPEC v1.7): token/head products,
//    their sum, or the last word address past 2^32 must fail with ERR_CONFIG
//    before any SPAD request; an address that does not overflow but lies past
//    the SPAD must fail with ERR_SPAD.
//  - Conv width (REQ-CL-024): 128 is legal, 129 is ERR_CONFIG.
//  - Matrix output line contract (v1.5): a 4-byte but not 16-byte aligned
//    dst uses the 32-bit write fallback; with the accumulate bit the same dst
//    is ERR_CONFIG.
class ccl_boundary2_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_boundary2_seq)
    function new(string name = "ccl_boundary2_seq"); super.new(name); endfunction

    task fp_odd(bit fp16);
        ccl_launch_item it = new_item(fp16 ? 8'h51 : 8'h50, 1);
        int unsigned len = 2 * $urandom_range(16, 0) + 1;
        bit [15:0] nan = fp16 ? 16'h7e00 : 16'h7fc0;
        wait_engine_idle(1);
        fill_half(it.src0, (len + 1) / 2, fp16); fill_half(it.src1, (len + 1) / 2, fp16);
        for (int s = 0; s < 2; s++) begin
            bit [31:0] a = (s ? it.src1 : it.src0) + 4 * (len / 2);
            ccl_mem_pkg::write_word(a, {nan, ccl_mem_pkg::read_word(a) & 32'h0000_ffff});
        end
        clear_dst(it.dst, 64);
        it.length = len; it.k = len; it.m = 1; it.n = 1;
        launch(it);
        wait_engine_idle(1);
    endtask

    task kv_bad(bit [7:0] op, int kind);
        ccl_launch_item it = new_item(op, 6);
        wait_engine_idle(6);
        it.length = 8; it.k = 8; it.src1 = 0;
        it.src0_stride = 32'd16; it.src1_stride = 32'd64; it.aux0 = {16'd1, 16'd1};
        fill_word(win(6, 0), 2048); clear_dst(win(6, 3), 64);
        case (kind)
            0: begin it.aux0 = {16'd0, 16'hffff}; it.src0_stride = 32'h0002_0000; end  // token product > 2^32
            1: begin it.aux0 = {16'hffff, 16'd0}; it.src1_stride = 32'h0002_0000; end  // head product > 2^32
            2: begin it.aux0 = {16'h8000, 16'h8000};                                  // sum > 2^32
                     it.src0_stride = 32'h0001_0000; it.src1_stride = 32'h0001_0000; end
            3: begin if (op == 8'h43) it.dst = 32'hffff_fff0; else it.src0 = 32'hffff_fff0; // last word past 2^32
                     it.aux0 = 0; end
            default: it.aux0 = {16'd0, 16'h4000};   // offset 1 MiB: no overflow, past the SPAD
        endcase
        if (kind < 4) begin
            expect_error[6] = ERR_CONFIG; launch_fault_pending = F_CONFIG;
        end else begin
            expect_error[6] = ERR_SPAD; launch_fault_pending = (op == 8'h43) ? F_PROT_WR : F_PROT_RD;
        end
        launch(it);
        wait_engine_idle(6);
    endtask

    task conv_width(int unsigned w);
        ccl_launch_item it = new_item(8'h16, 5);
        wait_engine_idle(5);
        it.m = 3; it.n = w; it.length = 9; it.k = 9;
        fill_int8(it.src0, 4 * 3 * w); fill_int8(it.src1, 64); clear_dst(it.dst, 4 * w);
        if (w > 128) begin expect_error[5] = ERR_CONFIG; launch_fault_pending = F_CONFIG; end
        launch(it);
        wait_engine_idle(5);
    endtask

    task matrix_dst4(bit acc);
        ccl_launch_item it = new_item(8'h30, 3);
        wait_engine_idle(3);
        it.m = 16; it.n = 16; it.k = 4; it.length = 4; it.bias_enable = $urandom_range(1, 0);
        it.dst = it.dst + 4 * $urandom_range(3, 1);
        it.flags[7] = acc;
        fill_int8(it.src0, 'h400); fill_int8(it.src1, 'h400); fill_word(it.bias_base, 16);
        fill_word(it.dst, 16 * 16, -1000, 1000);
        launch(it);
        wait_engine_idle(3);
    endtask

    task body();
        concurrent = 1'b0;
        repeat (6) begin fp_odd(1'b1); fp_odd(1'b0); end
        for (int k = 0; k < 5; k++) begin kv_bad(8'h43, k); kv_bad(8'h44, k); end
        conv_width(128); conv_width(129); conv_width(3);
        repeat (3) begin matrix_dst4(1'b0); matrix_dst4(1'b1); end
    endtask
endclass

// TP30 (REQ-PC-005): two engines done in the same cycle, for every engine
// pair. Each engine's launch-to-done time is measured alone first; the longer
// command of a pair is launched first and the second follows after the
// difference, swept by -4..+4 cycles until both done pulses coincide. The
// scoreboard checks both results against the golden model as usual.
class ccl_same_done_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_same_done_seq)
    function new(string name = "ccl_same_done_seq"); super.new(name); endfunction
    int L[7];
    int unsigned base_seed;
    // the same operands every time, so each command takes the same cycles
    task run_same(int e);
        process::self().srandom(base_seed + e);
        run_engine_fixed(e);
    endtask
    int unsigned coincident = 0, pairs = 0;

    task measure(int e);
        int n = 0;
        wait_engine_idle(e);
        run_same(e);
        while (vif.engine_done[e] !== 1'b1) begin @(posedge vif.aclk); n++; end
        L[e] = n;
    endtask

    // N engines: the longest starts first, every other engine i starts d[i]
    // cycles later; each try moves d[i] by its done time minus the first's.
    // The launches go through the sequencer one by one.
    task automatic align(int q[$], output bit hit);
        int f = q[0], d[7], o[$];
        hit = 0;
        foreach (q[i]) if (L[q[i]] > L[f]) f = q[i];
        foreach (q[i]) if (q[i] != f) begin o.push_back(q[i]); d[q[i]] = L[f] - L[q[i]]; end
        for (int tr = 0; tr < 16 && !hit; tr++) begin
            int td[7];
            foreach (q[i]) begin wait_engine_idle(q[i]); td[q[i]] = -1; end
            fork
                begin
                    run_same(f);
                    foreach (o[i]) begin
                        automatic int e = o[i];
                        fork begin repeat ((d[e] > 0) ? d[e] : 0) @(posedge vif.aclk); run_same(e); end join_none
                    end
                    wait fork;
                end
                begin
                    int tc = 0, left = q.size();
                    while (left != 0) begin
                        @(posedge vif.aclk); tc++;
                        foreach (q[i]) if (td[q[i]] < 0 && vif.engine_done[q[i]] === 1'b1) begin
                            td[q[i]] = tc; left--;
                        end
                    end
                end
            join
            hit = 1;
            foreach (o[i]) begin
                if (td[o[i]] != td[f]) hit = 0;
                d[o[i]] += td[f] - td[o[i]];
            end
            foreach (q[i]) wait_engine_idle(q[i]);
        end
    endtask

    task body();
        concurrent = 1'b1;
        base_seed = $urandom;
        for (int e = 0; e < 7; e++) if (e != 2 || CNM_PRESENT) begin
            measure(e); measure(e);   // second run: same operand sizes, steady state
        end
        for (int a = 0; a < 7; a++) for (int b = a + 1; b < 7; b++) begin
            int f, s; bit hit = 0;
            if ((a == 2 || b == 2) && !CNM_PRESENT) continue;
            if (L[a] >= L[b]) begin f = a; s = b; end else begin f = b; s = a; end
            pairs++;
            // adaptive offset: d is the start of s relative to f (negative:
            // s first); each try moves d by the observed done difference
            begin
                int d = L[f] - L[s];
                for (int tr = 0; tr < 12 && !hit; tr++) begin
                    int diff = 0;
                    int x = (tr >= 6) ? (tr % 2 ? 1 : -1) : 0;  // late tries: nudge by one
                    wait_engine_idle(f); wait_engine_idle(s);
                    fork
                        begin
                            if (d + x >= 0) begin
                                run_same(f); repeat (d + x) @(posedge vif.aclk); run_same(s);
                            end else begin
                                run_same(s); repeat (-(d + x)) @(posedge vif.aclk); run_same(f);
                            end
                        end
                        begin
                            int tf = -1, ts = -1, tc = 0;
                            while (tf < 0 || ts < 0) begin
                                @(posedge vif.aclk); tc++;
                                if (tf < 0 && vif.engine_done[f] === 1'b1) tf = tc;
                                if (ts < 0 && vif.engine_done[s] === 1'b1) ts = tc;
                            end
                            diff = tf - ts;
                        end
                    join
                    hit = (diff == 0);
                    `uvm_info("CCL_SAME_DONE", $sformatf("pair %0d/%0d d=%0d done_f-done_s=%0d",
                              f, s, d + x, diff), UVM_HIGH)
                    d = d + x + diff;
                    wait_engine_idle(f); wait_engine_idle(s);
                end
            end
            coincident += hit;
            `uvm_info("CCL_SAME_DONE", $sformatf("pair %0d/%0d L=%0d/%0d same_cycle=%0b",
                      f, s, L[f], L[s], hit), UVM_LOW)
        end
        `uvm_info("CCL_SAME_DONE", $sformatf("coincident=%0d/%0d", coincident, pairs), UVM_LOW)
        // three engines done in the same cycle
        begin
            int trip[5][3] = '{'{0, 1, 3}, '{3, 4, 6}, '{1, 5, 6}, '{0, 4, 5}, '{2, 3, 6}};
            int unsigned th = 0, tn = 0;
            foreach (trip[k]) begin
                int q[$] = {trip[k][0], trip[k][1], trip[k][2]};
                if (!CNM_PRESENT && (q[0] == 2 || q[1] == 2 || q[2] == 2)) continue;
                tn++;
                begin bit h; align(q, h); th += h; end
            end
            `uvm_info("CCL_SAME_DONE", $sformatf("triple coincident=%0d/%0d", th, tn), UVM_LOW)
        end
        concurrent = 1'b0;
    endtask
endclass

// TP32: abort and watchdog in every cycle of a command, for every engine.
// Each engine runs one fixed command with the same operands every time
// (ccl_same_done_seq::run_same); after measuring its length L, the abort is
// placed at 1..L-1 cycles after launch and, in a second pass, the watchdog
// limit is set to 1..L-1. Every state the command passes through thus sees
// both terminations, which makes the state -> ERROR arcs deterministic
// instead of depending on random timing.
class ccl_err_sweep_seq extends ccl_same_done_seq;
    `uvm_object_utils(ccl_err_sweep_seq)
    int unsigned step = 1;
    function new(string name = "ccl_err_sweep_seq"); super.new(name); endfunction
    int variant = 0;
    // variant 1 reaches states the default commands skip: the scalar bias
    // read, Matrix A prefetch over several K groups, the SFU stream LayerNorm
    // square root
    task run_v(int e);
        process::self().srandom(base_seed + 16 * variant + e);
        if (variant == 0) run_engine_fixed(e);
        else case (e)
            0: begin
                ccl_launch_item it = new_item(8'h11, 0);
                it.m = 4; it.k = 4; it.length = 4; it.bias_enable = 1'b1;
                prep_launch(it, 0, 16, 64, 4, 16, 0, -8, 7);
            end
            3: if (variant == 2) gemv_kfold(1, 32, 32); else matrix_gemm(16, 32, 8, 1, 2, 0);
            6: kv_scatter_append();
            default: if (variant == 2) sfu_norm_legacy(8'h38, 20, 1'b1, 1'b1); else begin
                ccl_launch_item it = new_item(8'h38, 4);
                it.length = 32; it.k = 32; it.aux0 = 4; it.bias_enable = 1'b1;
                prep_launch(it, 4, 128, 128, 32, 128, 1, -1024, 1023, 0, 32767);
            end
        endcase
    endtask
    task measure_v(int e);
        int n = 0;
        concurrent = 1'b1;
        wait_engine_idle(e);
        run_v(e);
        while (vif.engine_done[e] !== 1'b1) begin @(posedge vif.aclk); n++; end
        L[e] = n;
        concurrent = 1'b0;
        wait_engine_idle(e);
    endtask
    task sweep(int e);
        measure_v(e);
        `uvm_info("CCL_ERR_SWEEP", $sformatf("engine %0d variant %0d: %0d cycles", e, variant, L[e]), UVM_LOW)
        for (int a = 1; a < L[e]; a += step) begin
            wait_engine_idle(e);
            abort_after_next = a;
            run_v(e);
            wait_engine_idle(e);
        end
        for (int w = 1; w < L[e]; w += step) begin
            wait_engine_idle(e);
            watchdog_next = w;
            expect_error[e] = ERR_WATCHDOG;
            launch_fault_pending = F_WATCHDOG;
            run_v(e);
            watchdog_next = 0;
            wait_engine_idle(e);
        end
    endtask
    task body();
        concurrent = 1'b0;
        base_seed = $urandom;
        void'($value$plusargs("CCL_SWEEP_STEP=%d", step));
        // reproduce one launch: +CCL_SWEEP_REPRO=<engine>,<variant>,<abort cycle or 0>,<watchdog or 0>
        begin
            string r; int re, rv, ra, rw;
            if ($value$plusargs("CCL_SWEEP_REPRO=%s", r) && $sscanf(r, "%d,%d,%d,%d", re, rv, ra, rw) == 4) begin
                variant = rv; measure_v(re);
                abort_after_next = ra;
                if (rw != 0) begin watchdog_next = rw; expect_error[re] = ERR_WATCHDOG; launch_fault_pending = F_WATCHDOG; end
                run_v(re); watchdog_next = 0;
                wait_engine_idle(re);
                return;
            end
        end
        variant = 0;
        for (int e = 0; e < 7; e++) if (e != 2 || CNM_PRESENT) sweep(e);
        variant = 1;
        sweep(0); sweep(3); sweep(4);
        // variant 2: Matrix B bulk fill over two panels, SFU legacy
        // LayerNorm (length 20, gamma=1, beta), KV byte-scatter append
        variant = 2;
        sweep(3); sweep(4); sweep(6);
    endtask
endclass

// TP35: SPEC 4.2.2 priority between an injected SPAD fault and abort or the
// watchdog, per engine. Every launch is replayed with the same operands and
// fault (deterministic per engine/fault), first alone to find the edge D at
// which the engine sees the fault, then with core_abort and with a watchdog
// limit swept across D. The tb priority monitor checks the completion code
// against the frozen table whenever two classes meet in the first event
// cycle, and the SPEC first-sampled-error rule for Mixed FP across cycles;
// the scoreboard accepts the injected code, ERR_ABORT, or (watchdog sweep)
// ERR_WATCHDOG and still checks late writes and the result prefix.
class ccl_prio2_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_prio2_seq)
    int unsigned base_seed;
    int unsigned span_lo = 8, span_hi = 4;
    function new(string name = "ccl_prio2_seq"); super.new(name); endfunction

    // kind 0: read protection (first read), 1: parity on the first read
    // lane, 2: parity after 5 good lanes, 3: write protection (first write)
    task fault_run(int e, int kind);
        wait_engine_idle(e);
        process::self().srandom(base_seed + 64 * e + 8 * kind);
        case (kind)
            0, 3: begin
                ccl_mem_pkg::eprot_lo[e] = win(e, (kind == 0) ? 0 : 3);
                ccl_mem_pkg::eprot_hi[e] = ccl_mem_pkg::eprot_lo[e] + 32'h4000;
                ccl_mem_pkg::eprot_en[e] = 1'b1;
                expect_error[e] = fault_code(e, 1'b0);
                launch_fault_pending = (kind == 0) ? F_PROT_RD : F_PROT_WR;
            end
            default: begin
                ccl_mem_pkg::eparity_skip[e] = (kind == 1) ? 0 : 5;
                ccl_mem_pkg::eparity_arm[e] = 1'b1;
                expect_error[e] = fault_code(e, 1'b1);
                launch_fault_pending = F_PARITY;
            end
        endcase
        run_engine_fixed(e);
        wait_engine_idle(e);
    endtask

    task sweep(int e, int kind);
        longint unsigned d;
        int lo;
        fault_run(e, kind);
        d = last_fault_delta[e];
        `uvm_info("CCL_PRIO2", $sformatf("engine %0d fault kind %0d: fault seen %0d edges after launch, done after %0d",
            e, kind, d, last_done_delta[e]), UVM_LOW)
        if (d == 0) begin
            `uvm_warning("CCL_PRIO2", $sformatf("engine %0d fault kind %0d never reached the engine; sweep skipped", e, kind))
            return;
        end
        lo = (int'(d) > span_lo) ? int'(d) - span_lo : 1;
        for (int a = lo; a <= int'(d) + span_hi; a++) begin
            abort_after_next = a;
            fault_run(e, kind);
        end
        for (int w = lo; w <= int'(d) + span_hi; w++) begin
            watchdog_next = w;
            expect_alt[e] = ERR_WATCHDOG;
            fault_run(e, kind);
            watchdog_next = 0;
        end
    endtask

    task body();
        concurrent = 1'b0;
        base_seed = $urandom;
        for (int e = 0; e < 7; e++) begin
            if (e == 2 && !CNM_PRESENT) continue;
            for (int kind = 0; kind < 4; kind++) sweep(e, kind);
        end
    endtask
endclass

// TP33: functional coverage closure, from the cov7 holes.
// - Macro opcodes 0x40..0x42 reaching the cluster: ai_accel_opcode_decode
//   marks them valid but selects no engine, so they start the scalar engine
//   (cluster SPEC start conditions), which must reject them with ERR_OP
//   before any SPAD access.
// - Every opcode once with an abort shortly after launch (op x abort).
// - SPAD read latency 1 (faster than the product's 2) on every engine.
class ccl_cov_close_seq extends ccl_mixed_seq;
    `uvm_object_utils(ccl_cov_close_seq)
    function new(string name = "ccl_cov_close_seq"); super.new(name); endfunction

    task macro_launch(bit [7:0] op);
        ccl_launch_item it = new_item(op, 0);
        wait_engine_idle(0);
        it.length = 16; it.k = 16; it.m = 4; it.n = 4;
        fill_int8(it.src0, 'h100); fill_int8(it.src1, 'h100); clear_dst(it.dst, 'h100);
        expect_error[0] = ERR_OP;
        launch_fault_pending = F_CONFIG;
        launch(it);
        wait_engine_idle(0);
    endtask

    task body();
        int unsigned lmin = ccl_mem_pkg::lat_min, lmax = ccl_mem_pkg::lat_max;
        concurrent = 1'b0;
        for (bit [7:0] op = 8'h40; op <= 8'h42; op++) begin macro_launch(op); macro_launch(op); end
        foreach (ccl_all_ops::ops[i]) begin
            abort_after_next = $urandom_range(24, 1);
            run_op(ccl_all_ops::ops[i], 1'b0);
            wait_all_idle();
        end
        ccl_mem_pkg::lat_min = 1; ccl_mem_pkg::lat_max = 1;
        foreach (ccl_all_ops::ops[i]) begin
            run_op(ccl_all_ops::ops[i], 1'b0);
            run_op(ccl_all_ops::ops[i], 1'b1);
        end
        wait_all_idle();
        concurrent = 1'b1;
        mixed_launches = 60;
        super.body();   // mixed faults and concurrency at latency 1
        ccl_mem_pkg::lat_min = lmin; ccl_mem_pkg::lat_max = lmax;
    endtask
endclass

// TP34: FSM arc closure, from the int2 FSM holes (see TESTPLAN section 9).
// - SFU legacy LayerNorm at lengths 16 and 32 (exact power-of-two mean and
//   variance) and 20, with gamma from src1 or src1=0, beta on and off;
//   legacy RMSNorm with src1=0.
// - SFU legacy REQUANT_I8 with linear INT8 packing (flags[4]): a destination
//   one word below src0 keeps it off the stream path.
// - Matrix bias in word mode (bias base not 16-byte aligned): a protection
//   window on the bias words and a parity error on the first word-port read.
// - Matrix 0x52 B bulk fill (M=1, N>16, no bias) with a destination that is
//   word- but not 16-byte aligned, so each panel ends through ST_NEXT.
// - FP dot: an abort, parity, protection or watchdog error followed by a
//   launch with an invalid configuration (pending error -> ERR_CONFIG).
class ccl_fsm_close_seq extends ccl_mixed_seq;
    `uvm_object_utils(ccl_fsm_close_seq)
    function new(string name = "ccl_fsm_close_seq"); super.new(name); endfunction

    task requant_pack_legacy(int unsigned len);
        ccl_launch_item it = new_item(8'h36, 4);
        wait_engine_idle(4);
        it.length = len; it.k = len; it.flags = 8'h10; it.shift = 5'($urandom_range(8, 0));
        it.activation = 0;
        it.src0 = it.src0 + 32'h100;
        it.dst = it.src0 - 4;
        fill_word(it.src0 - 4, len + 1, -40000, 40000);
        if (fault_next == F_PROT_WR) fault_next = F_PROT_RD;  // dst lies in the src0 window
        finish_launch(it, 4);
    endtask

    task matrix_bias_fault(bit parity);
        ccl_launch_item it = new_item(8'h30, 3);
        it.m = 16; it.n = 32; it.k = 16; it.length = 16; it.bias_enable = 1'b1;
        it.shift = 0; it.activation = 0;
        it.bias_base = it.bias_base + 4;   // word mode: bias base not 16-byte aligned
        wait_engine_idle(3);
        fill_int8(it.src0, 16*16); fill_int8(it.src1, 16*32);
        fill_word(it.bias_base, 32); clear_dst(it.dst, 4*16*32);
        if (parity) begin
            ccl_mem_pkg::parity_word_only = 1'b1;
            ccl_mem_pkg::eparity_skip[3] = 0;
            ccl_mem_pkg::eparity_arm[3] = 1'b1;
            expect_error[3] = fault_code(3, 1'b1);
            launch_fault_pending = F_PARITY;
        end else begin
            ccl_mem_pkg::eprot_lo[3] = it.bias_base;
            ccl_mem_pkg::eprot_hi[3] = it.bias_base + 4*32;
            ccl_mem_pkg::eprot_en[3] = 1'b1;
            expect_error[3] = fault_code(3, 1'b0);
            launch_fault_pending = F_PROT_RD;
        end
        launch(it);
        wait_engine_idle(3);
        ccl_mem_pkg::parity_word_only = 1'b0;
    endtask

    task gemv_bulk_unaligned(bit [15:0] n, bit [15:0] k);
        ccl_launch_item it = new_item(8'h52, 3);
        it.m = 1; it.n = n; it.k = k; it.length = k; it.bias_enable = 1'b0;
        it.flags = 8'd0; it.shift = 0; it.activation = 0;
        it.dst = it.dst + 4;
        prep_launch(it, 3, 16*((k+15)/16), k*((n+15)/16)*16, 0, 4*n, 0, -8, 7);
    endtask

    task fp_error_then_config(fault_e f);
        ccl_launch_item it = new_item(8'h51, 1);
        it.length = 16; it.k = 16; it.m = 1; it.n = 1;
        wait_engine_idle(1);
        fill_half(it.src0, 16, 1'b1); fill_half(it.src1, 16, 1'b1); clear_dst(it.dst, 64);
        if (f == F_ABORT) abort_after_next = $urandom_range(6, 2);
        else fault_next = f;
        finish_launch(it, 1);
        wait_engine_idle(1);
        it = new_item(8'h51, 1);
        it.length = 0; it.k = 0; it.m = 1; it.n = 1;
        expect_error[1] = ERR_CONFIG;
        launch_fault_pending = F_CONFIG;
        launch(it);
        wait_engine_idle(1);
    endtask

    task body();
        int unsigned ln_lens[3] = '{16, 32, 20};
        int unsigned rq_lens[5] = '{1, 4, 7, 16, 61};
        concurrent = 1'b0;
        foreach (ln_lens[i])
            for (int g = 0; g < 2; g++)
                for (int b = 0; b < 2; b++) sfu_norm_legacy(8'h38, ln_lens[i], g[0], b[0]);
        for (int g = 0; g < 2; g++) begin
            sfu_norm_legacy(8'h33, 16, g[0], 1'b0);
            sfu_norm_legacy(8'h33, $urandom_range(64, 17), g[0], 1'b0);
        end
        foreach (rq_lens[i]) requant_pack_legacy(rq_lens[i]);
        matrix_bias_fault(1'b0); matrix_bias_fault(1'b1);
        matrix_bias_fault(1'b0); matrix_bias_fault(1'b1);
        gemv_bulk_unaligned(32, 32); gemv_bulk_unaligned(48, 64); gemv_bulk_unaligned(64, 16);
        fp_error_then_config(F_ABORT);
        fp_error_then_config(F_PARITY);
        fp_error_then_config(F_PROT_RD);
        fp_error_then_config(F_WATCHDOG);
        wait_all_idle();
        // the same shapes with the TP17 fault mix and other engines running
        concurrent = 1'b1;
        repeat (40) begin
            fault_next = pick_fault();
            if ($urandom_range(99, 0) < abort_pct) abort_after_next = $urandom_range(400, 1);
            case ($urandom_range(3, 0))
                0: sfu_norm_legacy($urandom_range(1, 0) ? 8'h38 : 8'h33, $urandom_range(1, 0) ? 16 : 32,
                                   $urandom_range(1, 0), $urandom_range(1, 0));
                1: requant_pack_legacy($urandom_range(64, 1));
                2: gemv_bulk_unaligned(16 * $urandom_range(4, 2), 16 * $urandom_range(4, 1));
                default: begin
                    int others[5] = '{0, 1, 2, 5, 6};
                    run_engine(others[$urandom_range(4, 0)]);
                end
            endcase
        end
        wait_all_idle();
    endtask
endclass

// TP36: data and shape edges the random mix does not reach.
//  - Matrix GEMM with a bias next to +/-(2^31-1): the 32-bit result
//    saturates in the post-process step.
//  - Mixed FP accumulator: BF16 products near 2^127 overflow the FP32 sum
//    to +/-Inf; x*y + x*(-y) cancels exactly to +0; a large term cancelled
//    by its negation leaves a small one.
//  - SFU legacy REQUANT_I8 with PACK_I8 + PACK_I8_TILE_A (flags 0x30) and a
//    destination one word below the source (legacy path, tile write order).
//  - 0x53 linearized INT8 output (aux0[7]) for N=4 (M<=64) and N=16.
//  - 0x53 elastic tile forwarding: a 16x16 capture (aux0[5]) consumed by the
//    next 0x53 (aux0[6], src0 = the captured dst, K=4 words); also a consume
//    request whose src0 misses the tag. Forwarding must not change results.
class ccl_edge_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_edge_seq)
    function new(string name = "ccl_edge_seq"); super.new(name); endfunction

    // acc=1: GEMM accumulate (flags[7]) onto old C values next to the same
    // extreme, so C_old + R saturates in the epilogue adder
    task matrix_bias_sat(bit neg, bit [4:0] shift, bit [1:0] act, bit acc = 1'b0);
        ccl_launch_item it = new_item(8'h30, 3);
        wait_engine_idle(3);
        it.m = 16; it.n = 32; it.k = 16; it.length = 16; it.bias_enable = 1'b1;
        it.shift = shift; it.activation = act; it.flags = {acc, 7'd0};
        fill_int8(it.src0, 16 * 16 * 4, -128, 127); fill_int8(it.src1, 32 * 16 * 4, -128, 127);
        for (int c = 0; c < 32; c++)
            ccl_mem_pkg::write_word(it.bias_base + 4 * c,
                neg ? 32'h8000_0000 + $urandom_range(300000, 0) : 32'h7fff_ffff - $urandom_range(300000, 0));
        if (acc) for (int w = 0; w < 16 * 32; w++)
            ccl_mem_pkg::write_word(it.dst + 4 * w,
                neg ? 32'h8000_0000 + $urandom_range(300000, 0) : 32'h7fff_ffff - $urandom_range(300000, 0));
        else clear_dst(it.dst, 4 * 16 * 32);
        finish_launch(it, 3);
    endtask

    task fp_edge(bit fp16, int kind);
        ccl_launch_item it = new_item(fp16 ? 8'h51 : 8'h50, 1);
        bit [15:0] a[$], b[$];
        bit [15:0] one = fp16 ? 16'h3c00 : 16'h3f80;
        bit [15:0] big = 16'h7f00;                 // BF16 2^127
        bit [15:0] x = fp16 ? {1'($urandom), 5'($urandom_range(20, 10)), 10'($urandom)} :
                              {1'($urandom), 8'($urandom_range(140, 110)), 7'($urandom)};
        bit [15:0] y = fp16 ? {1'b0, 5'($urandom_range(20, 10)), 10'($urandom)} :
                              {1'b0, 8'($urandom_range(140, 110)), 7'($urandom)};
        wait_engine_idle(1);
        case (kind)
            0: begin a = '{big, big}; b = '{one, one}; end                         // +Inf
            1: begin a = '{big ^ 16'h8000, big}; b = '{one, one ^ 16'h8000}; end   // -Inf
            2: begin a = '{big, big, x}; b = '{one, one, y}; end                   // Inf + finite
            3: begin a = '{x, x}; b = '{y, y ^ 16'h8000}; end                      // exact +0
            4: begin a = '{big, big ^ 16'h8000, x}; b = '{one, one, y}; end        // cancel, small left
            // 2^127 - 2^103 has 24 one bits; adding 2^127 ties to even and the
            // rounding carry overflows to +Inf (ai_fp32_add rounding-carry path)
            5: begin a = '{big, 16'h7300, big}; b = '{one, one ^ 16'h8000, one}; end
            // 1.5*2^-128 - 2^-128: the sum lands below 2^-126 (FP32 subnormal)
            7: begin a = '{16'h1f80, 16'h1f80}; b = '{16'h1fc0, 16'h9f80}; end
            // 1 - 2^-24 + 1 rounds up to exactly 2.0 (rounding carry, finite)
            default: begin a = '{one, 16'h3380, one}; b = '{one, one ^ 16'h8000, one}; end
        endcase
        if (fp16 && kind != 3) begin a = '{x, x}; b = '{y, y ^ 16'h8000}; end
        it.length = a.size(); it.k = a.size(); it.m = 1; it.n = 1;
        for (int i = 0; i < (a.size() + 1) / 2; i++) begin
            bit [15:0] a1 = (2*i + 1 < a.size()) ? a[2*i + 1] : 16'h0000;
            bit [15:0] b1 = (2*i + 1 < b.size()) ? b[2*i + 1] : 16'h0000;
            ccl_mem_pkg::write_word(it.src0 + 4*i, {a1, a[2*i]});
            ccl_mem_pkg::write_word(it.src1 + 4*i, {b1, b[2*i]});
        end
        clear_dst(it.dst, 64);
        finish_launch(it, 1);
    endtask

    task requant_tile_legacy(bit [15:0] m, bit [15:0] n);
        ccl_launch_item it = new_item(8'h36, 4);
        wait_engine_idle(4);
        it.m = m; it.n = n; it.length = m * n; it.k = m * n; it.flags = 8'h30;
        it.shift = 5'($urandom_range(8, 0)); it.activation = 0;
        it.src0 = it.src0 + 32'h100;
        it.dst = it.src0 - 4;
        fill_word(it.src0 - 4, m * n + 1, -40000, 40000);
        finish_launch(it, 4);
    endtask

    task matrix_lin(bit [15:0] m, bit [15:0] n, bit [15:0] k);
        ccl_launch_item it = new_item(8'h53, 3);
        wait_engine_idle(3);
        it.m = m; it.n = n; it.k = k; it.length = k;
        it.aux0 = 32'h80 | 32'($urandom_range(10, 0));
        fill_int8(it.src0, 4 * m * k, -128, 127); fill_int8(it.src1, 4 * n * k, -128, 127);
        clear_dst(it.dst, m * n);
        finish_launch(it, 3);
    endtask

    // capture a 16x16 tile at dst, then consume it (hit) or read another
    // src0 (miss) on the next 0x53
    task tile_forward(bit hit, bit [15:0] k1, bit [15:0] n2);
        ccl_launch_item c = new_item(8'h53, 3), u;
        wait_engine_idle(3);
        c.m = 16; c.n = 16; c.k = k1; c.length = k1;
        c.aux0 = 32'h20 | 32'($urandom_range(10, 0));
        fill_int8(c.src0, 4 * 16 * k1, -128, 127); fill_int8(c.src1, 4 * 16 * k1, -128, 127);
        clear_dst(c.dst, 256);
        finish_launch(c, 3);
        wait_engine_idle(3);
        u = new_item(8'h53, 3);
        u.m = 16; u.n = n2; u.k = 4; u.length = 4;
        u.src0 = hit ? c.dst : c.dst + 32'h400;
        if (!hit) fill_int8(u.src0, 256, -128, 127);
        u.src1 = win(3, 1) + 32'h2000; u.dst = win(3, 3) + 32'h2000;
        u.aux0 = 32'h40 | 32'($urandom_range(10, 0));
        fill_int8(u.src1, 4 * n2 * 4, -128, 127);
        clear_dst(u.dst, 16 * n2);
        finish_launch(u, 3);
        wait_engine_idle(3);
    endtask

    // 0x53 legacy (tile) output with M not a multiple of 16: no ping-pong
    // write-back, the per-line fallback path
    task matrix_fused_partial(bit [15:0] m, bit [15:0] n, bit [15:0] k);
        ccl_launch_item it = new_item(8'h53, 3);
        wait_engine_idle(3);
        it.m = m; it.n = n; it.k = k; it.length = k;
        it.aux0 = 32'($urandom_range(10, 0));
        fill_int8(it.src0, 4 * m * k, -128, 127); fill_int8(it.src1, 4 * n * k, -128, 127);
        clear_dst(it.dst, m * n);
        finish_launch(it, 3);
    endtask

    // random Matrix shapes (0x30 N=4..64, K=1..16; 0x52 M=1..16, N<=16 or
    // 32..128 step 16 (1 in 8 illegal), K=1..80, bias), half of them under SPAD back-pressure, for the
    // prefetch / B-group / panel paths fixed shapes do not reach
    task matrix_shape_sweep(int unsigned count);
        repeat (count) begin
            bit slow = $urandom_range(1, 0);
            wait_engine_idle(3);
            ccl_mem_pkg::ready_pct = slow ? $urandom_range(80, 40) : 100;
            ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = slow ? $urandom_range(6, 2) : 2;
            if ($urandom_range(1, 0))
                matrix_gemm(4 * $urandom_range(16, 1), 4 * $urandom_range(16, 1), $urandom_range(16, 1),
                            $urandom_range(1, 0), $urandom_range(3, 0), $urandom_range(2, 0));
            else begin
                // legal N (<=16 or a multiple of 16 up to 256); 1 in 8 an
                // illegal N that the core must reject with ERR_CONFIG
                int unsigned n = ($urandom_range(7, 0) == 0) ? $urandom_range(63, 17) :
                                 $urandom_range(1, 0) ? $urandom_range(16, 1) : 16 * $urandom_range(8, 2);
                gemv_kfold($urandom_range(16, 1), n, $urandom_range(80, 1), $urandom_range(1, 0));
            end
        end
        wait_engine_idle(3);
        ccl_mem_pkg::ready_pct = 100; ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = 2;
    endtask

    task body();
        concurrent = 1'b0;
        for (int i = 0; i < 2; i++) begin
            matrix_bias_sat(1'b0, 0, 0); matrix_bias_sat(1'b1, 0, 0);
            matrix_bias_sat(1'b0, 5'($urandom_range(3, 1)), 0);
            matrix_bias_sat(1'b1, 0, 2'd1);
            matrix_bias_sat(1'b0, 0, 0, 1'b1); matrix_bias_sat(1'b1, 0, 0, 1'b1);
        end
        for (int kind = 0; kind < 8; kind++) begin fp_edge(1'b0, kind); fp_edge(1'b0, kind); end
        repeat (3) fp_edge(1'b1, 3);
        requant_tile_legacy(4, 4); requant_tile_legacy(4, 8); requant_tile_legacy(8, 4);
        requant_tile_legacy(8, 12); requant_tile_legacy(16, 16);
        matrix_lin(4, 4, 1); matrix_lin(64, 4, 2); matrix_lin(16, 16, 4); matrix_lin(32, 16, 3);
        matrix_lin(128, 16, 1);
        matrix_lin(4, 16, 2); matrix_lin(8, 16, 3); matrix_lin(20, 16, 1); matrix_lin(36, 16, 4);
        matrix_lin(12, 4, 2); matrix_lin(20, 4, 1);
        matrix_fused_partial(4, 16, 2); matrix_fused_partial(8, 32, 4); matrix_fused_partial(20, 16, 3);
        matrix_fused_partial(12, 4, 1);
        matrix_shape_sweep(60);
        tile_forward(1'b1, 4, 16); tile_forward(1'b1, 2, 32); tile_forward(1'b0, 4, 16);
        tile_forward(1'b1, 1, 16);
        wait_all_idle();
    endtask
endclass

// TP38: SPAD faults in the later passes of the SFU legacy multi-pass
// operations (softmax / causal softmax 257..320, RMSNorm and LayerNorm past
// the row cache and short, residual add with an aliased destination). Every
// command is replayed with the same operands: once clean to count its read
// admissions R, then with one parity error at each pass boundary (L-1, L,
// L+1, 2L-1, ...), with the source window turned protected after L or 2L
// reads (protection in the second or third pass), and with a protected
// gamma (src1), beta (bias_base) or second residual source.
class ccl_sfu_phase_seq extends ccl_base_seq;
    `uvm_object_utils(ccl_sfu_phase_seq)
    int unsigned base_seed;
    function new(string name = "ccl_sfu_phase_seq"); super.new(name); endfunction

    // kind 0: clean, 1: parity after arg good reads, 2: window slot arg
    // protected from the start, 3: source slots protected after arg reads
    task legacy(bit [7:0] op, int unsigned len, bit beta, int kind, int unsigned arg);
        int e = 4;
        ccl_launch_item it = new_item(op, e);
        wait_engine_idle(e);
        process::self().srandom(base_seed + 4096 * op + len);
        it.shift = 0; it.activation = 0; it.flags = 8'd0;
        it.length = len; it.k = len;
        case (op)
            8'h32, 8'h39: begin
                if (op == 8'h39) it.aux0 = len / 2;
                fill_word(it.src0, len, -2048, 2047); clear_dst(it.dst, 4 * len);
            end
            8'h33, 8'h38: begin
                it.aux0 = 4; it.bias_enable = beta;
                fill_word(it.src0, len, -1024, 1023); fill_word(it.src1, len, 0, 32767);
                if (beta) fill_word(it.bias_base, len);
                clear_dst(it.dst, 4 * len);
            end
            default: begin  // 0x34 residual, dst one word below src0
                it.src0 = it.src0 + 32'h100; it.src1 = it.src1 + 32'h100; it.dst = it.src0 - 4;
                fill_word(it.src0 - 4, len + 1, -100000, 100000);
                fill_word(it.src1 - 4, len + 1, -100000, 100000);
            end
        endcase
        case (kind)
            1: begin
                ccl_mem_pkg::eparity_skip[e] = arg; ccl_mem_pkg::eparity_arm[e] = 1'b1;
                expect_error[e] = ERR_PARITY; launch_fault_pending = F_PARITY;
            end
            2: begin
                ccl_mem_pkg::eprot_lo[e] = win(e, arg); ccl_mem_pkg::eprot_hi[e] = win(e, arg) + 32'h4000;
                ccl_mem_pkg::eprot_en[e] = 1'b1;
                expect_error[e] = ERR_PROTECTION; launch_fault_pending = F_PROT_RD;
            end
            3: begin
                expect_error[e] = ERR_PROTECTION; launch_fault_pending = F_PROT_RD;
                fork begin
                    @(posedge vif.aclk iff vif.engine_busy[e] === 1'b1);
                    while (vif.engine_busy[e] === 1'b1 && ccl_mem_pkg::rd_count[e] < arg) @(posedge vif.aclk);
                    // every source slot (src0, gamma/src1, beta), not dst: the
                    // row-cache LayerNorm reads only gamma/beta after pass 1
                    if (vif.engine_busy[e] === 1'b1) begin
                        ccl_mem_pkg::eprot_lo[e] = win(e, 0); ccl_mem_pkg::eprot_hi[e] = win(e, 3);
                        ccl_mem_pkg::eprot_en[e] = 1'b1;
                    end
                end join_none
            end
            default: ;
        endcase
        launch(it);
        wait_engine_idle(e);
    endtask

    task sweep(bit [7:0] op, int unsigned len, bit beta);
        int unsigned r, pts[$], dyn[$];
        legacy(op, len, beta, 0, 0);
        r = ccl_mem_pkg::rd_count[4];
        `uvm_info("CCL_SFU_PHASE", $sformatf("op 0x%02h len %0d beta %0d: %0d reads", op, len, beta, r), UVM_LOW)
        pts = '{0, len - 1, len, len + 1, 2 * len - 1, 2 * len, 2 * len + 1, 3 * len - 1, 3 * len,
                r / 3, r / 2, r - 2, r - 1};
        pts = pts.unique();
        foreach (pts[i]) if (pts[i] < r) legacy(op, len, beta, 1, pts[i]);
        dyn = '{len, len + 1, 2 * len, 2 * len + 1, r - 2};
        dyn = dyn.unique();
        foreach (dyn[i]) if (dyn[i] > 0 && dyn[i] < r - 1) legacy(op, len, beta, 3, dyn[i]);
        if (op == 8'h33 || op == 8'h38 || op == 8'h34) legacy(op, len, beta, 2, 1);  // gamma / second source
        if (op == 8'h38 && beta) legacy(op, len, beta, 2, 2);                         // beta
    endtask

    task body();
        concurrent = 1'b0;
        base_seed = $urandom;
        sweep(8'h32, 260, 0); sweep(8'h39, 270, 0);
        sweep(8'h33, 1030, 0); sweep(8'h33, 40, 0);
        sweep(8'h38, 1030, 1); sweep(8'h38, 40, 1); sweep(8'h38, 20, 0);
        sweep(8'h34, 32, 0);
    endtask
endclass

// TP39: line/branch closure after the int6 gap review.
//  - Mixed FP deep cancellation: products 1, -2^-k, -1 accumulate to
//    1 - 2^-k and then 2^-k, so the FP32 adder normalizes the difference by
//    norm_shift = k (k = 13..24; 25/26 need a gap below 2^-24 relative,
//    which no two distinct FP32 values have). BF16 and FP16, both signs.
//  - 0x53 tile forwarding consume (K = 4 words) at SPAD read latency 1 and
//    2: with A taken from the forwarded lines, the B prefetch of the next
//    k group may land before lane 3 of the current one (the non-stage
//    k+2 prefetch kick).
//  - Configuration checks one term at a time: conv / depthwise conv height
//    < 3, width < 3, width > 128 (and the legal limits 3 and 128); KV append
//    (both modes) with a length that is not a multiple of four but a
//    capacity-consistent stride, and with a source span past 2^32.
class ccl_cov2_seq extends ccl_edge_seq;
    `uvm_object_utils(ccl_cov2_seq)
    function new(string name = "ccl_cov2_seq"); super.new(name); endfunction

    function bit [15:0] pow2_neg(bit fp16, int k);
        // 2^-k as BF16 (k <= 126) or FP16 (k <= 14 normal, 15..24 subnormal)
        if (!fp16) return {1'b0, 8'(127 - k), 7'd0};
        if (k <= 14) return {1'b0, 5'(15 - k), 10'd0};
        return 16'(1 << (24 - k));
    endfunction

    task fp_deep_cancel(bit fp16, int k, bit neg);
        ccl_launch_item it = new_item(fp16 ? 8'h51 : 8'h50, 1);
        bit [15:0] one = fp16 ? 16'h3c00 : 16'h3f80;
        bit [15:0] s = neg ? 16'h8000 : 16'h0000;
        bit [15:0] a[3], b[3];
        // FP16 2^-k for k > 14 is a product of two normals: 2^-12 * 2^-(k-12)
        bit [15:0] pa = (fp16 && k > 14) ? pow2_neg(1, 12) : pow2_neg(fp16, k);
        bit [15:0] pb = (fp16 && k > 14) ? pow2_neg(1, k - 12) : one;
        wait_engine_idle(1);
        a = '{one ^ s, pa ^ s, one ^ s};
        b = '{one, pb ^ 16'h8000, one ^ 16'h8000};
        it.length = 3; it.k = 3; it.m = 1; it.n = 1;
        ccl_mem_pkg::write_word(it.src0, {a[1], a[0]});
        ccl_mem_pkg::write_word(it.src0 + 4, {16'h0000, a[2]});
        ccl_mem_pkg::write_word(it.src1, {b[1], b[0]});
        ccl_mem_pkg::write_word(it.src1 + 4, {16'h0000, b[2]});
        clear_dst(it.dst, 64);
        finish_launch(it, 1);
    endtask

    // Launch that must fail with ERR_CONFIG before any SPAD access.
    task config_reject(ccl_launch_item it, int e);
        expect_error[e] = ERR_CONFIG;
        launch_fault_pending = F_CONFIG;
        launch(it);
        wait_engine_idle(e);
    endtask

    // Conv/depthwise conv geometry: each illegal term alone (height < 3,
    // width < 3, width > MAX_WIDTH=128), then the legal width limits 3 and 128.
    task conv_geometry(bit [7:0] op);
        int e = 5;
        bit [15:0] hw[3][2] = '{'{2, 8}, '{8, 2}, '{4, 129}};
        for (int i = 0; i < 3; i++) begin
            ccl_launch_item it = new_item(op, e);
            wait_engine_idle(e);
            it.m = hw[i][0]; it.n = hw[i][1]; it.length = 9; it.k = 9;
            fill_int8(it.src0, 'h400); fill_int8(it.src1, 64); clear_dst(it.dst, 'h400);
            config_reject(it, e);
        end
        for (int i = 0; i < 2; i++) begin
            ccl_launch_item it = new_item(op, e);
            it.m = 3; it.n = i ? 128 : 3; it.length = 9; it.k = 9;
            prep_launch(it, e, 4 * it.m * it.n, 64, 0, 4 * it.m * it.n, 0, -128, 127);
        end
    endtask

    // KV append geometry terms the int6 regression never isolated: a length
    // that is not a multiple of four with a capacity-consistent src1_stride
    // (capacity check passes), and a source span that wraps the 32-bit
    // address space; and a KV_READ (0x44) carrying an append flag, which is
    // defined only for 0x43. Both append modes; the illegal launch must not
    // touch the SPAD.
    task kv_geometry(bit [7:0] flags);
        int e = 6;
        for (int kind = 0; kind < 5; kind++) begin
            ccl_launch_item it = new_item((kind == 4) ? 8'h44 : 8'h43, e);
            int unsigned len = (kind < 3) ? 4 * kind + 6 : 16;   // 6, 10, 14, then 16 x2
            int unsigned cap = 4 * $urandom_range(4, 1);
            wait_engine_idle(e);
            it.flags = flags; it.length = len; it.k = len;
            it.src0_stride = 32'd16; it.src1_stride = cap * len;
            it.aux0 = {16'($urandom_range(3, 0)), 16'($urandom_range(cap - 1, 0))};
            if (kind == 3) it.src0 = 32'hffff_fff0;
            fill_word(it.dst, (4 * cap * 16) / 4 + 64, -2147483647, 2147483647);
            config_reject(it, e);
        end
    endtask

    task body();
        concurrent = 1'b0;
        conv_geometry(8'h16); conv_geometry(8'h17);
        kv_geometry(8'h01); kv_geometry(8'h02);
        for (int k = 13; k <= 24; k++) begin
            fp_deep_cancel(1'b0, k, 1'b0); fp_deep_cancel(1'b0, k, 1'b1);
            fp_deep_cancel(1'b1, k, 1'b0); fp_deep_cancel(1'b1, k, 1'b1);
        end
        for (int lat = 1; lat <= 2; lat++) begin
            wait_engine_idle(3);
            ccl_mem_pkg::ready_pct = 100; ccl_mem_pkg::lat_min = lat; ccl_mem_pkg::lat_max = lat;
            tile_forward(1'b1, 4, 16); tile_forward(1'b1, 4, 32); tile_forward(1'b1, 4, 64);
            tile_forward(1'b1, 2, 16); tile_forward(1'b0, 4, 32);
        end
        ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = 2;
        wait_all_idle();
    endtask
endclass

// TP40: Matrix condition closure (int7 cond review).
//  - Contract checks one term at a time, issued right after a 16x16 capture
//    so the forwarding tag is live: GEMV K-fold (0x52) with M > 16, K = 0,
//    transpose A, instance_count 2, or any batch stride; 0x53 linearized
//    output with transpose A/B, a batch stride, two instances, N=4 with
//    M=68, N=16 with M=516; 0x53 capture with two instances or a batch
//    stride; 0x53 consume with a source batch stride, two instances or
//    transpose A; 0x53 tile output with a destination batch stride that is
//    not a multiple of 16; 0x30 with M=0 or K=0 alone. All ERR_CONFIG.
//  - Legal launches the regression never issued: instance_count 0 (treated
//    as 1) on 0x30 and on a 0x53 capture/consume pair; 0x30 with a
//    destination batch stride that is a word but not a line multiple.
//  - Batched GEMM (0x31) over several row and column tiles, with transposes,
//    accumulate and a destination batch stride off the 16-byte grid (no
//    output overlap); 0x30/0x31 shapes for the GEMM B tile cache: M > 16
//    with transposed B, and N = 80 (five column tiles, cache disabled).
//  - One accumulate + bias GEMM (16x32, K=4) replayed with abort at every
//    cycle, watchdog at every cycle, parity after every read count, and
//    protection on the bias or the destination (accumulate read) window.
//    Parity is swept again at SPAD read latency 10.
//  - Write protection on one 16-byte output block during the output-overlap
//    write-back (32x32 GEMM), a tile capture, and the 0x53 per-line fallback
//    (M=20); 0x53 tile output with N=8 (valid_cols != 16, no ping-pong).
class ccl_mx_cov_seq extends ccl_cov2_seq;
    `uvm_object_utils(ccl_mx_cov_seq)
    int unsigned base_seed;
    function new(string name = "ccl_mx_cov_seq"); super.new(name); endfunction

    // capture a 16x16 tile so tile_forward_valid_r is set; returns its dst
    task capture16(output bit [31:0] tag);
        ccl_launch_item c = new_item(8'h53, 3);
        wait_engine_idle(3);
        c.m = 16; c.n = 16; c.k = 4; c.length = 4;
        c.aux0 = 32'h20;
        fill_int8(c.src0, 256, -128, 127); fill_int8(c.src1, 256, -128, 127);
        clear_dst(c.dst, 256);
        finish_launch(c, 3);
        wait_engine_idle(3);
        tag = c.dst;
    endtask

    function ccl_launch_item mx(bit [7:0] op, bit [15:0] m, bit [15:0] n, bit [15:0] k, bit [31:0] aux0);
        ccl_launch_item it = new_item(op, 3);
        it.m = m; it.n = n; it.k = k; it.length = k; it.aux0 = aux0;
        it.src1 = win(3, 1) + 32'h2000; it.dst = win(3, 3) + 32'h2000;
        return it;
    endfunction

    task contract_sweep();
        bit [31:0] tag;
        ccl_launch_item it;
        for (int i = 0; i < 29; i++) begin
            capture16(tag);
            case (i)
                0:  begin it = mx(8'h52, 17, 16, 8, 0); end
                1:  begin it = mx(8'h52, 4, 16, 0, 0); end
                2:  begin it = mx(8'h52, 4, 16, 8, 0); it.flags = 8'h02; end
                3:  begin it = mx(8'h52, 4, 16, 8, 0); it.instance_count = 2; end
                4:  begin it = mx(8'h52, 4, 16, 8, 0); it.src0_stride = 32'h100; end
                5:  begin it = mx(8'h52, 4, 16, 8, 0); it.src1_stride = 32'h100; end
                6:  begin it = mx(8'h52, 4, 16, 8, 0); it.dst_stride = 32'h100; end
                7:  begin it = mx(8'h53, 16, 16, 4, 32'h80); it.flags = 8'h02; end
                8:  begin it = mx(8'h53, 16, 16, 4, 32'h80); it.flags = 8'h04; end
                9:  begin it = mx(8'h53, 16, 16, 4, 32'h80); it.dst_stride = 32'h100; end
                10: begin it = mx(8'h53, 16, 16, 4, 32'h80); it.instance_count = 2; end
                11: begin it = mx(8'h53, 68, 4, 4, 32'h80); end
                12: begin it = mx(8'h53, 516, 16, 4, 32'h80); end
                13: begin it = mx(8'h53, 16, 16, 4, 32'h20); it.instance_count = 2; end
                14: begin it = mx(8'h53, 16, 16, 4, 32'h20); it.dst_stride = 32'h100; end
                15: begin it = mx(8'h53, 16, 16, 4, 32'h40); it.src0 = tag; it.src0_stride = 32'h100; end
                16: begin it = mx(8'h53, 16, 16, 4, 32'h40); it.src0 = tag; it.instance_count = 2; end
                17: begin it = mx(8'h53, 16, 16, 4, 32'h40); it.src0 = tag; it.flags = 8'h02; end
                18: begin it = mx(8'h53, 16, 16, 4, 0); it.instance_count = 2; it.dst_stride = 32'h104; end
                19: begin it = mx(8'h30, 0, 16, 4, 0); end
                20: begin it = mx(8'h30, 16, 16, 0, 0); end
                21: begin it = mx(8'h53, 16, 16, 4, 0); it.dst = it.dst + 4; end
                22: begin it = mx(8'h53, 16, 16, 4, 32'h40); it.src0 = tag; it.k = 2; it.length = 2; end
                23: begin it = mx(8'h53, 16, 16, 4, 32'h20); it.m = 32; end
                25: begin it = mx(8'h52, 4, 16, 8, 0); it.flags = 8'h04; end
                26: begin it = mx(8'h52, 4, 272, 8, 0); end
                27: begin it = mx(8'h53, 16, 32, 4, 32'h20); end
                28: begin it = mx(8'h53, 32, 16, 4, 32'h40); it.src0 = tag; end
                default: begin it = mx(8'h53, 16, 16, 4, 32'h40); it.src0 = tag; it.src0_stride = 32'h100; it.instance_count = 2; end
            endcase
            fill_int8(it.src1, 'h800, -128, 127);
            config_reject(it, 3);
        end
    endtask

    task legal_odd();
        bit [31:0] tag;
        ccl_launch_item it;
        // instance_count 0 on 0x30, and on a capture / consume pair
        it = mx(8'h30, 16, 32, 4, 0); it.instance_count = 0;
        prep_launch(it, 3, 'h800, 'h800, 0, 'h800, 0, -128, 127);
        wait_engine_idle(3);
        it = mx(8'h53, 16, 16, 4, 32'h20); it.instance_count = 0;
        prep_launch(it, 3, 'h800, 'h800, 0, 256, 0, -128, 127);
        wait_engine_idle(3); tag = it.dst;
        it = mx(8'h53, 16, 16, 4, 32'h40); it.instance_count = 0; it.src0 = tag;
        it.dst = win(3, 2);
        fill_int8(it.src1, 256, -128, 127); clear_dst(it.dst, 256);
        finish_launch(it, 3);
        wait_engine_idle(3);
        // single instance with a word-aligned, line-unaligned dst batch stride
        it = mx(8'h30, 16, 16, 4, 0); it.instance_count = 1; it.dst_stride = 32'h104;
        prep_launch(it, 3, 'h800, 'h800, 0, 'h800, 0, -128, 127);
        wait_engine_idle(3);
        // a plain 0x53 whose src0 is the live forwarding tag (no consume
        // request: A is read from the SPAD)
        capture16(tag);
        it = mx(8'h53, 16, 16, 4, 0); it.src0 = tag;
        fill_int8(it.src1, 256, -128, 127); clear_dst(it.dst, 256);
        finish_launch(it, 3);
        wait_engine_idle(3);
        // a failed command clears the tag; the consume that follows misses
        capture16(tag);
        it = mx(8'h53, 16, 16, 4, 32'h20); it.m = 32;
        config_reject(it, 3);
        it = mx(8'h53, 16, 16, 4, 32'h40); it.src0 = tag;
        fill_int8(it.src1, 256, -128, 127); clear_dst(it.dst, 256);
        finish_launch(it, 3);
        wait_engine_idle(3);
    endtask

    task batch_gemm(bit [7:0] op, bit [15:0] m, bit [15:0] n, bit [15:0] k, int unsigned inst,
                    bit [7:0] flags, bit [31:0] dst_bs);
        ccl_launch_item it = new_item(op, 3);
        it.m = m; it.n = n; it.k = k; it.length = k; it.flags = flags; it.aux0 = 0;
        it.instance_count = inst;
        it.src0_stride = 4 * m * k; it.src1_stride = 4 * n * k; it.dst_stride = dst_bs;
        if (flags[7]) acc_fill = 1;
        prep_launch(it, 3, 4 * m * k * inst, 4 * n * k * inst, 0, dst_bs * inst + 4 * m * n, 0, -128, 127);
        wait_engine_idle(3);
    endtask

    task batch_shapes();
        batch_gemm(8'h31, 32, 32, 4, 2, 8'h00, 32'h1000);
        batch_gemm(8'h31, 32, 16, 2, 3, 8'h02, 32'h800);
        batch_gemm(8'h31, 16, 48, 2, 2, 8'h04, 32'h0c00);
        batch_gemm(8'h31, 32, 32, 2, 2, 8'h06, 32'h1000);
        batch_gemm(8'h31, 32, 32, 2, 2, 8'h80, 32'h1000);
        batch_gemm(8'h31, 16, 16, 4, 3, 8'h00, 32'h404);
        batch_gemm(8'h31, 32, 32, 2, 2, 8'h00, 32'h1004);
        batch_gemm(8'h31, 32, 48, 2, 1, 8'h04, 32'h0);
        batch_gemm(8'h30, 32, 80, 2, 1, 8'h00, 32'h0);
        batch_gemm(8'h30, 48, 32, 3, 1, 8'h00, 32'h0);
    endtask

    // the accumulate + bias GEMM; kind 0 clean, 1 parity after arg reads,
    // 2 slot arg protected, 3 abort after arg cycles, 4 watchdog arg
    int unsigned L_mx;
    task acc_cmd(int kind, int unsigned arg);
        int e = 3;
        ccl_launch_item it = new_item(8'h30, e);
        wait_engine_idle(e);
        process::self().srandom(base_seed + 77);
        it.m = 16; it.n = 32; it.k = 4; it.length = 4; it.bias_enable = 1'b1;
        it.flags = 8'h81; it.shift = 2; it.activation = 1;
        fill_int8(it.src0, 256, -128, 127); fill_int8(it.src1, 512, -128, 127);
        fill_word(it.bias_base, 32);
        fill_word(it.dst, 512, -1000000, 1000000);
        case (kind)
            1: begin
                ccl_mem_pkg::eparity_skip[e] = arg; ccl_mem_pkg::eparity_arm[e] = 1'b1;
                expect_error[e] = ERR_PARITY; launch_fault_pending = F_PARITY;
            end
            2: begin
                ccl_mem_pkg::eprot_lo[e] = win(e, arg); ccl_mem_pkg::eprot_hi[e] = win(e, arg) + 32'h4000;
                ccl_mem_pkg::eprot_en[e] = 1'b1;
                expect_error[e] = ERR_PROTECTION; launch_fault_pending = F_PROT_RD;
            end
            3: abort_after_next = arg;
            4: begin
                watchdog_next = arg; expect_error[e] = ERR_WATCHDOG; launch_fault_pending = F_WATCHDOG;
            end
            default: ;
        endcase
        if (kind == 0) begin
            int n = 0;
            concurrent = 1'b1;
            launch(it);
            while (vif.engine_done[e] !== 1'b1) begin @(posedge vif.aclk); n++; end
            L_mx = n;
            concurrent = 1'b0;
        end else launch(it);
        watchdog_next = 0;
        wait_engine_idle(e);
    endtask

    task acc_fault_sweep();
        int unsigned r;
        acc_cmd(0, 0);
        r = ccl_mem_pkg::rd_count[3];
        `uvm_info("CCL_MX_COV", $sformatf("acc+bias GEMM: %0d cycles, %0d reads", L_mx, r), UVM_LOW)
        for (int unsigned i = 0; i < r; i++) acc_cmd(1, i);
        acc_cmd(2, 2); acc_cmd(2, 3);
        for (int unsigned a = 1; a < L_mx; a++) acc_cmd(3, a);
        for (int unsigned w = 1; w < L_mx; w++) acc_cmd(4, w);
        // long read latency: up to MAX_OUTSTANDING_READS in flight while the
        // accumulate / bias requests issue, and parity returning mid-issue
        ccl_mem_pkg::lat_min = 10; ccl_mem_pkg::lat_max = 10;
        for (int unsigned i = 0; i < r; i += 3) acc_cmd(1, i);
        ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = 2;
    endtask

    // write protection on one 16-byte output block at dst + off
    task mx_prot(ccl_launch_item it, int unsigned off, int unsigned a_bytes, int unsigned b_bytes,
                 int unsigned dst_bytes);
        int e = 3;
        wait_engine_idle(e);
        fill_int8(it.src0, a_bytes, -128, 127); fill_int8(it.src1, b_bytes, -128, 127);
        clear_dst(it.dst, dst_bytes);
        ccl_mem_pkg::eprot_lo[e] = it.dst + off; ccl_mem_pkg::eprot_hi[e] = it.dst + off + 16;
        ccl_mem_pkg::eprot_en[e] = 1'b1;
        expect_error[e] = ERR_PROTECTION; launch_fault_pending = F_PROT_WR;
        launch(it);
        wait_engine_idle(e);
    endtask

    // output-overlap write-back (32x32 GEMM), tile capture and the 0x53
    // per-line fallback (M=20), each with a protected block at several
    // places in the output; 0x53 tile output with N=8 (no ping-pong)
    task write_faults();
        int unsigned offs[$] = '{0, 'h40, 'h400, 'h800, 'hc40, 'hfc0};
        int unsigned c_offs[$] = '{0, 'h40, 'hf0};
        int unsigned p_offs[$] = '{0, 'h100, 'h130};
        ccl_launch_item it;
        foreach (offs[i]) begin
            it = mx(8'h30, 32, 32, 4, 0);
            mx_prot(it, offs[i], 'h800, 'h800, 'h1000);
        end
        foreach (c_offs[i]) begin
            it = mx(8'h53, 16, 16, 4, 32'h20);
            mx_prot(it, c_offs[i], 256, 256, 256);
        end
        foreach (p_offs[i]) begin
            it = mx(8'h53, 20, 16, 4, 0);
            mx_prot(it, p_offs[i], 320, 256, 320);
        end
        it = mx(8'h53, 16, 8, 4, 0);
        prep_launch(it, 3, 256, 128, 0, 128, 0, -128, 127);
        wait_engine_idle(3);
        it = mx(8'h53, 32, 8, 2, 0);
        prep_launch(it, 3, 256, 64, 0, 256, 0, -128, 127);
        wait_engine_idle(3);
    endtask

    task body();
        concurrent = 1'b0;
        base_seed = $urandom;
        write_faults();
        contract_sweep();
        legal_odd();
        batch_shapes();
        acc_fault_sweep();
        wait_all_idle();
    endtask
endclass
