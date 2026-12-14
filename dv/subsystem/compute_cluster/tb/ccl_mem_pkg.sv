`timescale 1ns/1ps

// Shared state between the SPAD responder (ccl_spad_bfm) and the UVM
// environment: the byte-addressed scratchpad image and the responder knobs.
// Package variables are visible to both modules and classes, so the
// scoreboard predicts from exactly the image the DUT reads and writes.
package ccl_mem_pkg;
    // Scratchpad images:
    //   intended_mem: what the sequence intended to preload
    //   mem:          actual SPAD image served by BFM to DUT
    bit [7:0] intended_mem[longint unsigned];
    bit [7:0] mem[longint unsigned];

    typedef struct {
        longint unsigned base_addr;
        int unsigned     region_size;
        int unsigned     byte_count;
        bit [31:0]       crc32;
        bit              is_dst;
        bit              checked;
    } preload_region_t;
    preload_region_t preload_regions[$];
    int unsigned     preload_txn_count = 0;

    // Level 3 Read Response & Transaction Shadow Queues (DUT-BFM wire audit)
    typedef struct {
        int              channel;    // 0=word, 1=banked, 2=cnm
        int              engine;
        longint unsigned addr[4];
        bit [31:0]       exp_data[4];
        bit [3:0]        lane_mask;
        longint unsigned req_edge;
        bit              exp_prot;
    } rd_txn_t;
    rd_txn_t         word_rd_shadow[7][$];
    rd_txn_t         banked_rd_shadow[$];
    rd_txn_t         cnm_rd_shadow[$];
    int unsigned     rd_rsp_checked = 0;
    int unsigned     rd_rsp_data_errors = 0;
    int unsigned     rd_rsp_orphan_errors = 0;
    int unsigned     rd_rsp_order_errors = 0;
    int unsigned     rd_rsp_drop_errors = 0;

    // Phase 3: Full SPAD Transaction Integrity record
    typedef struct {
        int              engine;
        bit              write;
        bit [31:0]       addr;
        bit [31:0]       data;
        bit [3:0]        strb;
        longint unsigned accept_cycle;
        longint unsigned response_cycle;
    } ccl_spad_transaction_t;
    ccl_spad_transaction_t spad_txn_log[$];
    ccl_spad_transaction_t spad_wr_txn[7][$];
    int unsigned           txn_integrity_errors = 0;

    // Responder knobs (set by tests through ccl_spad_cfg).
    int unsigned spad_bytes      = 32'h0008_0000;  // 512 KiB product SPAD
    int unsigned ready_pct       = 100;  // chance per cycle that a port may accept
    int unsigned lat_min         = 2;    // read latency after accept, cycles
    int unsigned lat_max         = 2;    // product timing: 2
    bit          single_grant    = 1'b1; // one accept per cycle, as ai_spad_arbiter
    bit          prot_enable     = 1'b0; // protection window active
    longint unsigned prot_lo     = 0;    // [prot_lo, prot_hi) is denied
    longint unsigned prot_hi     = 0;
    int unsigned parity_pct      = 0;    // chance that a read response carries a parity error
    bit [6:0]    parity_engines  = 7'h7f; // engines whose read responses may carry parity errors
    bit          parity_once     = 1'b0; // clear parity_pct after the first injected error
    int unsigned parity_skip     = 0;    // eligible read lanes to pass before injecting
    bit          parity_word_only = 1'b0; // inject only on word-port reads (Matrix bias in word mode)

    // Per-engine fault arms for concurrent random injection (TP17): a denied
    // window per engine, and one parity error on engine e after
    // eparity_skip[e] good read lanes. Cleared by the scoreboard at the
    // engine's completion.
    bit              eprot_en[7];
    longint unsigned eprot_lo[7], eprot_hi[7];
    bit              eparity_arm[7];
    int unsigned     eparity_skip[7];
    int unsigned     rd_count[7];   // read admissions since the engine's last launch
    bit          line_raw_error  = 1'b0; // force spad_line_raw_error on line accepts
    bit          corrupt_next_write = 1'b0; // self-check: flip bit 0 of the next word write
    int unsigned mut_matrix_addr_off = 0;   // MUT06: shift Matrix write addresses
    bit          mut_word_req_glitch = 1'b0; // MUT07: perturb word req_addr while stalled
    bit          mut_preload_corrupt = 1'b0; // MUT16/M07: flip 1 bit during preload_spad_image
    bit          mut_rsp_corrupt = 1'b0;     // MUT17/M10: flip 1 bit in read response data
    bit          mut_preload_drop_byte = 1'b0; // M08: drop 1 byte during preload_spad_image
    bit          mut_cnm_lane_swap = 1'b0;     // M09: swap CNM lane 0/1 read response
    bit          mut_wr_addr_off = 1'b0;       // M11: shift word write address by +4
    bit          mut_wr_data_corrupt = 1'b0;   // M12: flip bit 0 of word write data

    // Responder clock edge counter (advanced by ccl_spad_bfm).
    longint unsigned edge_count;

    // Fault ledger, per engine. fault_edge is the first edge at which the
    // engine could observe an injected error or an abort (0: none). A write
    // whose request was first presented more than FAULT_GRACE edges after
    // that edge is a late write: the engine kept producing results after the
    // fault. Requests already pending at the fault may still complete.
    localparam int unsigned FAULT_GRACE = 2;
    longint unsigned fault_edge[7];
    int unsigned     late_writes[7];
    int unsigned     fault_writes[7];   // write admissions after fault_edge (any start)

    // Write ledger: byte addresses each engine wrote since its last launch.
    longint unsigned wr_log[7][$];

    // Accepted reads not yet answered, per engine (word, banked and CNM).
    int unsigned inflight[7];

    // Statistics for coverage and reports.
    int unsigned stat_word_reads, stat_word_writes, stat_banked_reads;
    int unsigned stat_cnm_reads, stat_line_writes, stat_backpressure_cycles;
    int unsigned stat_prot_errors, stat_parity_errors, stat_max_latency;

    function automatic bit [31:0] crc32_step(bit [31:0] crc, bit [7:0] b);
        bit [31:0] c = crc ^ {24'd0, b};
        for (int i = 0; i < 8; i++)
            c = c[0] ? ((c >> 1) ^ 32'hEDB8_8320) : (c >> 1);
        return c;
    endfunction

    function automatic void write_intended_byte(longint unsigned addr, bit [7:0] val);
        intended_mem[addr] = val;
    endfunction

    function automatic void write_intended_word(longint unsigned addr, bit [31:0] data,
                                                bit [3:0] strb = 4'hf);
        for (int b = 0; b < 4; b++)
            if (strb[b]) intended_mem[addr + b] = data[b*8 +: 8];
    endfunction

    function automatic bit [31:0] read_intended_word(longint unsigned addr);
        bit [31:0] w = '0;
        for (int b = 0; b < 4; b++)
            if (intended_mem.exists(addr + b)) w[b*8 +: 8] = intended_mem[addr + b];
        return w;
    endfunction

    function automatic void register_preload_region(longint unsigned base_addr, int unsigned region_size, bit is_dst = 1'b0);
        preload_region_t r;
        r.base_addr   = base_addr;
        r.region_size = region_size;
        r.byte_count  = region_size;
        r.crc32       = 32'hFFFF_FFFF;
        r.is_dst      = is_dst;
        r.checked     = 1'b0;
        preload_regions.push_back(r);
    endfunction

    function automatic void preload_spad_image();
        foreach (preload_regions[idx]) begin
            if (!preload_regions[idx].checked && preload_regions[idx].crc32 == 32'hFFFF_FFFF) begin
                bit [31:0] crc = 32'hFFFF_FFFF;
                for (int unsigned i = 0; i < preload_regions[idx].region_size; i++) begin
                    longint unsigned a = preload_regions[idx].base_addr + i;
                    bit [7:0] v = intended_mem.exists(a) ? intended_mem[a] : 8'h00;
                    mem[a] = v;
                    crc = crc32_step(crc, v);
                end
                preload_regions[idx].crc32 = crc ^ 32'hFFFF_FFFF;
                preload_txn_count++;
                if (mut_preload_corrupt && preload_regions[idx].region_size > 0) begin
                    mem[preload_regions[idx].base_addr] ^= 8'h01;
                    mut_preload_corrupt = 1'b0;
                end
                if (mut_preload_drop_byte && preload_regions[idx].region_size > 0) begin
                    mem.delete(preload_regions[idx].base_addr);
                    mut_preload_drop_byte = 1'b0;
                end
            end
        end
    endfunction

    function automatic void write_word(longint unsigned addr, bit [31:0] data,
                                       bit [3:0] strb = 4'hf);
        for (int b = 0; b < 4; b++)
            if (strb[b]) mem[addr + b] = data[b*8 +: 8];
    endfunction

    function automatic bit [31:0] read_word(longint unsigned addr);
        bit [31:0] w = '0;
        for (int b = 0; b < 4; b++)
            if (mem.exists(addr + b)) w[b*8 +: 8] = mem[addr + b];
        return w;
    endfunction

    function automatic bit denied(longint unsigned addr, int unsigned bytes);
        if (addr + bytes > spad_bytes) return 1'b1;
        if (prot_enable && (addr < prot_hi) && (addr + bytes > prot_lo)) return 1'b1;
        for (int e = 0; e < 7; e++)
            if (eprot_en[e] && (addr < eprot_hi[e]) && (addr + bytes > eprot_lo[e])) return 1'b1;
        return 1'b0;
    endfunction

    function automatic void mark_fault(int e, longint unsigned edge_n);
        if (fault_edge[e] == 0 || edge_n < fault_edge[e]) fault_edge[e] = edge_n;
    endfunction

    function automatic void clear_fault(int e);
        fault_edge[e] = 0; late_writes[e] = 0; fault_writes[e] = 0;
        wr_log[e].delete();
        rd_count[e] = 0;
    endfunction

    // Called by the responder for every admitted write of engine e whose
    // request was first presented at edge req_start.
    function automatic void note_write(int e, longint unsigned req_start);
        if (fault_edge[e] == 0 || edge_count <= fault_edge[e]) return;
        fault_writes[e]++;
        if (req_start > fault_edge[e] + FAULT_GRACE) late_writes[e]++;
    endfunction

    function automatic void disarm(int e);
        eprot_en[e] = 1'b0; eparity_arm[e] = 1'b0; eparity_skip[e] = 0;
    endfunction

    function automatic void clear_shadow_queues();
        for (int e = 0; e < 7; e++) word_rd_shadow[e].delete();
        banked_rd_shadow.delete();
        cnm_rd_shadow.delete();
    endfunction

    function automatic void clear();
        intended_mem.delete();
        mem.delete();
        preload_regions.delete();
        preload_txn_count = 0;
        clear_shadow_queues();
        spad_txn_log.delete();
        for (int e = 0; e < 7; e++) spad_wr_txn[e].delete();
        txn_integrity_errors = 0;
        rd_rsp_checked = 0; rd_rsp_data_errors = 0; rd_rsp_orphan_errors = 0;
        rd_rsp_order_errors = 0; rd_rsp_drop_errors = 0;
        stat_word_reads = 0; stat_word_writes = 0; stat_banked_reads = 0;
        stat_cnm_reads = 0; stat_line_writes = 0; stat_backpressure_cycles = 0;
        stat_prot_errors = 0; stat_parity_errors = 0; stat_max_latency = 0;
        mut_matrix_addr_off = 0; mut_word_req_glitch = 1'b0;
        mut_preload_corrupt = 1'b0; mut_rsp_corrupt = 1'b0;
        mut_preload_drop_byte = 1'b0; mut_cnm_lane_swap = 1'b0;
        mut_wr_addr_off = 1'b0; mut_wr_data_corrupt = 1'b0;
        for (int e = 0; e < 7; e++) begin clear_fault(e); disarm(e); end
    endfunction
endpackage
