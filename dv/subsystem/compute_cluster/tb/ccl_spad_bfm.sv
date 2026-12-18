`timescale 1ns/1ps

// Reactive scratchpad responder for the stand-alone compute-cluster bench.
// It stands in for ai_compute_spad_mux + ai_spad_arbiter + the scratchpad
// subsystem and serves every SPAD port of ai_accel_compute_cluster:
//   - seven single-word engine ports (scalar, FP, banked/CNM, Matrix, SFU,
//     Conv, KV), one request in flight each;
//   - the Matrix banked 4-word read port, in order, many in flight;
//   - the four CNM lanes, admitted as one transaction;
//   - the Matrix 128-bit line write port.
// Admission is combinational on valid, as in ai_spad_arbiter. With
// single_grant=1 one port is admitted per cycle (round-robin), otherwise every
// requesting port may be admitted. A per-cycle random gate (ready_pct) adds
// back-pressure. Read data is sampled at admission and returned lat_min..
// lat_max cycles later (product timing is 2). Protection and range errors are
// reported in the admission cycle, except CNM, whose error travels with the
// response, matching the subsystem pipeline. All state is in ccl_mem_pkg.
module ccl_spad_bfm (
    input  logic         clk,
    input  logic         resetn,
    // engine word ports, index order of ai_accel_top: {kv,conv,sfu,matrix,banked,fp,scalar}
    input  logic [6:0]   req_valid,
    input  logic [6:0]   req_write,
    input  logic [223:0] req_addr,
    input  logic [223:0] req_wdata,
    output logic [6:0]   engine_core_ready,
    output logic [6:0]   engine_core_protection_error,
    output logic [6:0]   engine_core_rsp_valid,
    output logic [223:0] engine_core_rsp_rdata,
    output logic [6:0]   engine_core_rsp_error,
    // Matrix banked reads
    input  logic         banked_valid,
    input  logic [31:0]  banked_addr,
    output logic         arb_banked_ready,
    output logic         banked_protection_error,
    output logic         banked_rsp_valid,
    output logic [31:0]  banked_data0, banked_data1, banked_data2, banked_data3,
    output logic [3:0]   banked_parity,
    // CNM lanes
    input  logic [3:0]   cnm_valid,
    input  logic [31:0]  cnm_addr0, cnm_addr1, cnm_addr2, cnm_addr3,
    output logic [3:0]   arb_cnm_ready,
    output logic [3:0]   cnm_rsp_valid,
    output logic [31:0]  cnm_data0, cnm_data1, cnm_data2, cnm_data3,
    output logic [3:0]   cnm_parity,
    output logic         cnm_protection_error,
    // Matrix line writes
    input  logic         line_valid,
    input  logic         line_write,
    input  logic [31:0]  line_addr,
    input  logic [127:0] line_wdata,
    input  logic [15:0]  line_wstrb,
    output logic         arb_core_line_ready,
    output logic         line_prot_error,
    output logic         spad_line_raw_error
);
    import ccl_mem_pkg::*;

    localparam int PORTS = 10;  // 0..6 word, 7 banked, 8 CNM, 9 line
    localparam int P_BANKED = 7, P_CNM = 8, P_LINE = 9;

    typedef struct { longint unsigned due; bit [31:0] data; bit err; } word_rsp_t;
    typedef struct { longint unsigned due; bit [31:0] d[4]; bit [3:0] par; } banked_rsp_t;
    typedef struct { longint unsigned due; bit [3:0] lanes; bit [31:0] d[4];
                     bit [3:0] par; bit prot; } cnm_rsp_t;

    word_rsp_t   word_q[7][$];
    banked_rsp_t banked_q[$];
    cnm_rsp_t    cnm_q[$];
    longint unsigned word_last_due[7], banked_last_due, cnm_last_due;
    longint unsigned req_start[PORTS];  // edge at which the pending request was first seen
    logic            allow_r;
    int unsigned     rr_r;
    logic [PORTS-1:0] port_valid, grant;

    function automatic bit [31:0] word_addr(int i); return req_addr[i*32 +: 32]; endfunction
    // like ai_scratchpad: out of range, protected, or not word aligned
    function automatic bit word_bad(int i);
        return denied(word_addr(i), 4) || (word_addr(i) & 32'h3) != 0;
    endfunction
    function automatic int unsigned pick_latency();
        return (lat_max > lat_min) ? $urandom_range(lat_max, lat_min) : lat_min;
    endfunction
    // Engine that owns a port: word ports map 1:1, banked and line are
    // Matrix (3), the CNM lanes belong to the banked/CNM engine (2).
    function automatic int port_engine(int p);
        return (p < 7) ? p : (p == P_CNM) ? 2 : 3;
    endfunction
    function automatic bit parity_hit(int e, bit word_port = 1'b0);
        bit hit;
        if (parity_word_only && !word_port) return 1'b0;
        if (eparity_arm[e]) begin
            if (eparity_skip[e] != 0) begin eparity_skip[e]--; return 1'b0; end
            eparity_arm[e] = 1'b0;
            return 1'b1;
        end
        if (parity_pct == 0 || !parity_engines[e]) return 1'b0;
        if (parity_skip != 0) begin parity_skip--; return 1'b0; end
        hit = ($urandom_range(99, 0) < parity_pct);
        if (hit && parity_once) parity_pct = 0;
        return hit;
    endfunction

    always_comb begin
        port_valid = {line_valid, |cnm_valid, banked_valid, req_valid};
        grant = '0;
        if (allow_r && resetn) begin
            if (!single_grant) grant = port_valid;
            else
                for (int k = 0; k < PORTS; k++) begin
                    automatic int p = (rr_r + k) % PORTS;
                    if (port_valid[p] && grant == '0) grant[p] = 1'b1;
                end
        end
        engine_core_ready = grant[6:0];
        for (int i = 0; i < 7; i++)
            engine_core_protection_error[i] = grant[i] && word_bad(i);
        arb_banked_ready = grant[P_BANKED];
        banked_protection_error = grant[P_BANKED] &&
            (denied(banked_addr, 16) || (banked_addr[3:0] != 4'd0));
        arb_cnm_ready = grant[P_CNM] ? cnm_valid : 4'd0;
        arb_core_line_ready = grant[P_LINE];
        line_prot_error = grant[P_LINE] && denied(line_addr, 16);
        spad_line_raw_error = grant[P_LINE] && line_raw_error;
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            for (int i = 0; i < 7; i++) begin word_q[i].delete(); word_last_due[i] = 0; end
            banked_q.delete(); cnm_q.delete();
            banked_last_due = 0; cnm_last_due = 0; edge_count = 0;
            for (int p = 0; p < PORTS; p++) req_start[p] = 0;
            for (int e = 0; e < 7; e++) inflight[e] = 0;
            allow_r <= 1'b0; rr_r <= 0;
            engine_core_rsp_valid <= '0; engine_core_rsp_rdata <= '0; engine_core_rsp_error <= '0;
            banked_rsp_valid <= 1'b0; banked_parity <= '0;
            {banked_data0, banked_data1, banked_data2, banked_data3} <= '0;
            cnm_rsp_valid <= '0; cnm_parity <= '0; cnm_protection_error <= 1'b0;
            {cnm_data0, cnm_data1, cnm_data2, cnm_data3} <= '0;
        end else begin
            edge_count++;
            allow_r <= (ready_pct >= 100) || ($urandom_range(99, 0) < ready_pct);
            if (|port_valid && !(|grant)) stat_backpressure_cycles++;
            for (int p = 0; p < PORTS; p++)
                if (!port_valid[p]) req_start[p] = 0;
                else if (req_start[p] == 0) req_start[p] = edge_count;
            // admissions
            for (int i = 0; i < 7; i++) if (grant[i]) begin
                automatic bit prot = word_bad(i);
                if (prot) begin stat_prot_errors++; mark_fault(i, edge_count); end
                if (req_write[i]) begin
                    note_write(i, req_start[i]);
                    if (!prot) begin
                        automatic longint unsigned wa = word_addr(i) + ((i == 3) ? mut_matrix_addr_off : 0) + (mut_wr_addr_off ? 4 : 0);
                        automatic bit [31:0] wd = req_wdata[i*32 +: 32];
                        if (corrupt_next_write) wd[0] = ~wd[0];
                        if (mut_wr_data_corrupt) wd[0] = ~wd[0];
                        write_word(wa, wd);
                        for (int b = 0; b < 4; b++) wr_log[i].push_back(wa + b);
                        mut_wr_addr_off = 1'b0;
                        mut_wr_data_corrupt = 1'b0;
                    end
                    corrupt_next_write = 1'b0;
                    stat_word_writes++;
                end else begin
                    automatic word_rsp_t r;
                    automatic int unsigned lat = pick_latency();
                    r.due = edge_count + lat - 1;
                    if (r.due <= word_last_due[i]) r.due = word_last_due[i] + 1;
                    word_last_due[i] = r.due;
                    r.data = prot ? 32'd0 : read_word(word_addr(i));
                    r.err = prot || parity_hit(i, 1'b1);
                    if (r.err && !prot) stat_parity_errors++;
                    if (lat > stat_max_latency) stat_max_latency = lat;
                    word_q[i].push_back(r);
                    inflight[i]++;
                    rd_count[i]++;
                    stat_word_reads++;
                end
            end
            if (grant[P_BANKED]) begin
                automatic banked_rsp_t r;
                r.due = edge_count + pick_latency() - 1;
                if (r.due <= banked_last_due) r.due = banked_last_due + 1;
                banked_last_due = r.due;
                if (denied(banked_addr, 16) || (banked_addr[3:0] != 4'd0)) begin
                    stat_prot_errors++; mark_fault(3, edge_count);
                end
                for (int b = 0; b < 4; b++) begin
                    r.d[b] = read_word({banked_addr[31:4], 4'd0} + 4*b);
                    r.par[b] = parity_hit(3);
                end
                if (|r.par) stat_parity_errors++;
                banked_q.push_back(r);
                inflight[3]++;
                rd_count[3]++;
                stat_banked_reads++;
            end
            if (grant[P_CNM]) begin
                automatic cnm_rsp_t r;
                automatic bit [31:0] a[4];
                a = '{cnm_addr0, cnm_addr1, cnm_addr2, cnm_addr3};
                r.due = edge_count + pick_latency() - 1;
                if (r.due <= cnm_last_due) r.due = cnm_last_due + 1;
                cnm_last_due = r.due;
                r.lanes = cnm_valid; r.prot = 1'b0;
                for (int b = 0; b < 4; b++) begin
                    // lane b reads bank b of the row its address selects
                    r.d[b] = read_word({a[b][31:4], b[1:0], 2'b00});
                    r.par[b] = cnm_valid[b] && parity_hit(2);
                    if (cnm_valid[b] && (denied(a[b], 4) || (a[b][1:0] != 2'd0))) r.prot = 1'b1;
                end
                cnm_q.push_back(r);
                inflight[2]++;
                rd_count[2]++;
                stat_cnm_reads++;
            end
            if (grant[P_LINE] && (denied(line_addr, 16) || line_raw_error)) begin
                stat_prot_errors++; mark_fault(3, edge_count);
            end
            if (grant[P_LINE] && line_write) note_write(3, req_start[P_LINE]);
            if (grant[P_LINE] && line_write && !denied(line_addr, 16) && !line_raw_error) begin
                automatic longint unsigned la = {line_addr[31:4], 4'd0} + mut_matrix_addr_off;
                for (int b = 0; b < 16; b++)
                    if (line_wstrb[b]) begin
                        mem[la + b] = line_wdata[b*8 +: 8];
                        wr_log[3].push_back(la + b);
                    end
                stat_line_writes++;
            end
            if (grant[P_LINE] && !line_write)
                $error("ccl_spad_bfm: Matrix line read admitted; the cluster has no line read data path");
            if (|grant)
                for (int p = 0; p < PORTS; p++) if (grant[p]) begin
                    rr_r <= (p + 1) % PORTS;
                    req_start[p] = 0;
                end
            // responses due at this edge
            engine_core_rsp_valid <= '0; engine_core_rsp_error <= '0;
            for (int i = 0; i < 7; i++)
                if (word_q[i].size() != 0 && word_q[i][0].due <= edge_count) begin
                    automatic word_rsp_t r = word_q[i].pop_front();
                    automatic bit [31:0] rsp_d = r.data;
                    inflight[i]--;
                    if (mut_rsp_corrupt) begin
                        rsp_d[0] = ~rsp_d[0];
                        mut_rsp_corrupt = 1'b0;
                    end
                    engine_core_rsp_valid[i] <= 1'b1;
                    engine_core_rsp_rdata[i*32 +: 32] <= rsp_d;
                    engine_core_rsp_error[i] <= r.err;
                    if (r.err) mark_fault(i, edge_count + 1);
                end
            banked_rsp_valid <= 1'b0; banked_parity <= '0;
            if (banked_q.size() != 0 && banked_q[0].due <= edge_count) begin
                automatic banked_rsp_t r = banked_q.pop_front();
                inflight[3]--;
                banked_rsp_valid <= 1'b1;
                {banked_data3, banked_data2, banked_data1, banked_data0} <= {r.d[3], r.d[2], r.d[1], r.d[0]};
                banked_parity <= r.par;
                if (|r.par) mark_fault(3, edge_count + 1);
            end
            cnm_rsp_valid <= '0; cnm_parity <= '0; cnm_protection_error <= 1'b0;
            if (cnm_q.size() != 0 && cnm_q[0].due <= edge_count) begin
                automatic cnm_rsp_t r = cnm_q.pop_front();
                inflight[2]--;
                cnm_rsp_valid <= r.lanes;
                if (mut_cnm_lane_swap) begin
                    {cnm_data3, cnm_data2, cnm_data1, cnm_data0} <= {r.d[3], r.d[2], r.d[0], r.d[1]};
                    mut_cnm_lane_swap = 1'b0;
                end else begin
                    {cnm_data3, cnm_data2, cnm_data1, cnm_data0} <= {r.d[3], r.d[2], r.d[1], r.d[0]};
                end
                cnm_parity <= r.par;
                cnm_protection_error <= r.prot;
                if (r.prot) stat_prot_errors++;
                if (|r.par) stat_parity_errors++;
                if (r.prot || |r.par) mark_fault(2, edge_count + 1);
            end
        end
    end
endmodule
