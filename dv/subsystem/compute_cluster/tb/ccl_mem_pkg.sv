`timescale 1ns/1ps

// Shared state between the SPAD responder (ccl_spad_bfm) and the UVM
// environment: the byte-addressed scratchpad image and the responder knobs.
// Package variables are visible to both modules and classes, so the
// scoreboard predicts from exactly the image the DUT reads and writes.
package ccl_mem_pkg;
    // Scratchpad image. Bytes that were never written read as 0 in the
    // responder; the golden models treat them as missing input.
    bit [7:0] mem[longint unsigned];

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

    function automatic void clear();
        mem.delete();
        stat_word_reads = 0; stat_word_writes = 0; stat_banked_reads = 0;
        stat_cnm_reads = 0; stat_line_writes = 0; stat_backpressure_cycles = 0;
        stat_prot_errors = 0; stat_parity_errors = 0; stat_max_latency = 0;
        for (int e = 0; e < 7; e++) begin clear_fault(e); disarm(e); end
    endfunction
endpackage
