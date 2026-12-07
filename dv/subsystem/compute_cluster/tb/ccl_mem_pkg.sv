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
    bit          line_raw_error  = 1'b0; // force spad_line_raw_error on line accepts
    bit          corrupt_next_write = 1'b0; // self-check: flip bit 0 of the next word write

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
        return 1'b0;
    endfunction

    function automatic void clear();
        mem.delete();
        stat_word_reads = 0; stat_word_writes = 0; stat_banked_reads = 0;
        stat_cnm_reads = 0; stat_line_writes = 0; stat_backpressure_cycles = 0;
        stat_prot_errors = 0; stat_parity_errors = 0; stat_max_latency = 0;
    endfunction
endpackage
