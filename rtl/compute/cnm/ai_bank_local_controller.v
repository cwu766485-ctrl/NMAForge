`timescale 1ns / 1ps

// One bank-local controller for the CNM A2.2 datapath.
//
// The controller owns the address sequence, ping-pong A operand buffer and
// local accumulator for exactly one physical scratchpad bank.  Its request
// interface connects only to the matching lane of the CNM scratchpad port.
// At the B-response/compute boundary it prefetches the following A word,
// which overlaps the next read with the current dot4 accumulation.
module ai_bank_local_controller #(
    parameter [1:0] LANE_ID = 2'd0
)(
    input wire clk,
    input wire resetn,
    input wire start,
    input wire abort,
    input wire [31:0] src0_base,
    input wire [31:0] src1_base,
    input wire [15:0] length,
    output reg req_valid, output reg [31:0] req_addr, input wire req_ready,
    input wire rsp_valid, input wire [31:0] rsp_data, input wire rsp_parity_error,
    output reg done, output reg error,
    // 1 from start until the lane retires; the core waits for all lanes to
    // drop it before it completes a failed command.
    output reg busy,
    output reg signed [63:0] local_sum,
    output reg [31:0] read_issue_events, output reg [31:0] prefetch_events,
    output reg [31:0] compute_events, output reg [31:0] response_wait_cycles
);
    localparam [2:0] ST_IDLE   = 3'd0;
    localparam [2:0] ST_A_REQ  = 3'd1;
    localparam [2:0] ST_B_REQ  = 3'd2;
    localparam [2:0] ST_WAIT_A = 3'd3;
    localparam [2:0] ST_WAIT_B = 3'd4;
    localparam [2:0] ST_DONE   = 3'd5;
    localparam [2:0] ST_ERROR  = 3'd6;
    localparam [2:0] ST_PREFETCH_A = 3'd7;

    reg [2:0] state_r;
    // Accepted reads whose response has not arrived (A and B: at most 2).
    // A failed or stopped lane retires only after they drained, so no stale
    // response can reach the next command.
    reg [1:0] rd_outstanding_r;
    wire rd_accept = req_valid && req_ready;
    wire rd_return = rsp_valid && (rd_outstanding_r != 2'd0);
    wire rd_drained = ((rd_outstanding_r - {1'b0, rd_return}) == 2'd0) && !rd_accept;
    reg [31:0] src0_r, src1_r;
    reg [15:0] length_r, k_r;
    reg [31:0] a_buf0_r, a_buf1_r;
    reg a_response_seen_r;

    // The alternating buffers retain A[k] while the matching B[k] response
    // is received.  A's low K bit is therefore the ping-pong selector.
    wire       select_a_buffer1 = k_r[0];
    wire [31:0] a_word = select_a_buffer1 ? a_buf1_r : a_buf0_r;
    // Enable the PE only on the same B-response beat that updates the local
    // accumulator and compute-event counter.  All other cycles are isolated.
    wire compute_enable = (state_r == ST_WAIT_B) && rsp_valid && !rsp_parity_error;
    wire signed [31:0] partial_sum;
    wire signed [63:0] sum_next = local_sum + {{32{partial_sum[31]}},partial_sum};

    wire last_k = (k_r == length_r - 1'b1);
    wire [31:0] lane_offset = {28'd0,LANE_ID,2'b00};
    wire [31:0] k_byte_offset = ({16'd0,k_r} << 4);
    wire [31:0] next_k_byte_offset = ({16'd0,k_r + 1'b1} << 4);
    wire [31:0] a_addr = src0_r + k_byte_offset + lane_offset;
    wire [31:0] b_addr = src1_r + k_byte_offset + lane_offset;
    wire [31:0] next_a_addr = src0_r + next_k_byte_offset + lane_offset;
    wire waiting_for_response = (state_r == ST_WAIT_A) || (state_r == ST_WAIT_B);

    ai_bank_pe local_pe(.act_word(a_word), .weight_word(rsp_data),
                        .compute_enable(compute_enable), .partial_sum(partial_sum));

    always @(*) begin
        req_valid = 1'b0;
        req_addr = a_addr;
        case (state_r)
            ST_A_REQ: begin req_valid=1'b1; req_addr=a_addr; end
            ST_B_REQ: begin req_valid=1'b1; req_addr=b_addr; end
            // B response is consumed this cycle.  If more work remains,
            // issue the next A request without a dead scheduler cycle.
            ST_WAIT_B: if (rsp_valid && !last_k) begin
                req_valid=1'b1; req_addr=next_a_addr;
            end
            // If the next-A request is denied on the B-response cycle, retain
            // it as an ordinary held request until the arbiter accepts it.
            ST_PREFETCH_A: begin req_valid=1'b1; req_addr=next_a_addr; end
            default: begin end
        endcase
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            state_r<=ST_IDLE; src0_r<=0; src1_r<=0; length_r<=0; k_r<=0;
            a_buf0_r<=0; a_buf1_r<=0; busy<=0; done<=0; error<=0; local_sum<=0;
            a_response_seen_r<=1'b0; rd_outstanding_r<=2'd0;
            read_issue_events<=0; prefetch_events<=0; compute_events<=0; response_wait_cycles<=0;
        end else begin
            done<=0;
            rd_outstanding_r <= rd_outstanding_r + {1'b0, rd_accept} - {1'b0, rd_return};
            if (state_r==ST_IDLE && start)
                response_wait_cycles<=0;
            else if (busy && waiting_for_response && !rsp_valid)
                response_wait_cycles<=response_wait_cycles+1'b1;
            // abort also carries the core's stop request (watchdog, another
            // lane's error); ST_ERROR then drains this lane's reads.
            if (busy && abort && state_r!=ST_ERROR) state_r<=ST_ERROR;
            else case (state_r)
                ST_IDLE: if (start) begin
                    src0_r<=src0_base; src1_r<=src1_base; length_r<=length; k_r<=0;
                    local_sum<=0; busy<=1; error<=0; a_response_seen_r<=1'b0;
                    read_issue_events<=0; prefetch_events<=0; compute_events<=0;
                    if (length==0) state_r<=ST_ERROR; else state_r<=ST_A_REQ;
                end
                ST_A_REQ: if (req_ready) begin
                    read_issue_events<=read_issue_events+1'b1;
                    a_response_seen_r<=1'b0;
                    state_r<=ST_B_REQ;
                end
                ST_B_REQ: begin
                    if (req_ready)
                        read_issue_events<=read_issue_events+1'b1;
                    // The A response can arrive while B is backpressured.
                    // Capture it independently of B's request handshake so
                    // it cannot be lost before ST_WAIT_A is entered.
                    if (rsp_valid && rsp_parity_error)
                        state_r<=ST_ERROR;
                    else begin
                        if (rsp_valid) begin
                            if (select_a_buffer1) a_buf1_r<=rsp_data;
                            else a_buf0_r<=rsp_data;
                        end
                        if (req_ready) begin
                            if (rsp_valid || a_response_seen_r) begin
                                a_response_seen_r<=1'b0;
                                state_r<=ST_WAIT_B;
                            end else
                                state_r<=ST_WAIT_A;
                        end else if (rsp_valid) begin
                            a_response_seen_r<=1'b1;
                        end
                    end
                end
                ST_WAIT_A: if (rsp_valid) begin
                    if (rsp_parity_error) state_r<=ST_ERROR;
                    else begin
                        if (select_a_buffer1) a_buf1_r<=rsp_data; else a_buf0_r<=rsp_data;
                        a_response_seen_r<=1'b0;
                        state_r<=ST_WAIT_B;
                    end
                end
                ST_WAIT_B: if (rsp_valid) begin
                    if (rsp_parity_error) state_r<=ST_ERROR;
                    else begin
                        local_sum<=sum_next;
                        compute_events<=compute_events+1'b1;
                        if (last_k) state_r<=ST_DONE;
                        else if (req_ready) begin
                            read_issue_events<=read_issue_events+1'b1;
                            prefetch_events<=prefetch_events+1'b1;
                            k_r<=k_r+1'b1;
                            a_response_seen_r<=1'b0;
                            state_r<=ST_B_REQ;
                        end else state_r<=ST_PREFETCH_A;
                    end
                end
                ST_PREFETCH_A: if (req_ready) begin
                    read_issue_events<=read_issue_events+1'b1;
                    prefetch_events<=prefetch_events+1'b1;
                    k_r<=k_r+1'b1;
                    a_response_seen_r<=1'b0;
                    state_r<=ST_B_REQ;
                end
                ST_DONE: begin busy<=0; done<=1; state_r<=ST_IDLE; end
                ST_ERROR: if (rd_drained) begin busy<=0; done<=1; error<=1; state_r<=ST_IDLE; end
                default: state_r<=ST_IDLE;
            endcase
        end
    end
endmodule
