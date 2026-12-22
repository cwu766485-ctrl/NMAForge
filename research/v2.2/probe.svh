`define MAT dut.compute_cluster_u.tensor_matrix_u
`define SF dut.compute_cluster_u.tensor_sfu_u.stream_u
`define ARB dut.spad_arbiter_u
`define PD dut.parallel_compute_dispatcher_u
integer r1fd;
initial begin
    r1fd = $fopen("probe.trace","w");
    $fdisplay(r1fd,"config %0d %0d %0b %0b %0b %0b %0b %0b %0b %0b",
        `MAT.ARRAY_SIZE,`MAT.MAX_OUTSTANDING_READS,`MAT.ENABLE_A_TILE_CACHE,
        `MAT.ENABLE_NEXT_K_PREFETCH,`MAT.ENABLE_GEMM_B_TILE_CACHE,
        `MAT.ENABLE_ELASTIC_TILE_FORWARDING,`MAT.ENABLE_FUSED_PINGPONG_WRITEBACK,
        `MAT.ENABLE_MATRIX_OUTPUT_OVERLAP,`MAT.ENABLE_MATRIX_DIRECT_PREFETCH,
        `MAT.ENABLE_GEMM_OPERAND_STAGE);
end
wire [15:0] r1mask = {dut.cmdq_event_on_complete, `PD.cplq_full,
    `PD.decode_now && !`PD.desc_engine_ready, `PD.decode_now && !`PD.dependencies_ready,
    dut.cmdq_tail != dut.processor_cmdq_head, dut.qdma_own, dut.matrix_perf_mac_active,
    dut.cpl_busy, dut.spad_desc_busy,dut.processor_busy,dut.dma_busy,
    dut.kv_busy,dut.conv_busy,|dut.engine_busy[2:0],dut.sfu_busy,dut.matrix_busy};
wire [15:0] r1req = {2'b0,`ARB.dma_line_ready,`ARB.dma_ready,`ARB.banked_ready,
    `ARB.core_line_ready,`ARB.core_ready,`ARB.cpl_ready,`ARB.desc_ready,
    `ARB.dma_line_valid,`ARB.dma_valid,`ARB.banked_valid,
    `ARB.core_line_valid,`ARB.core_valid,`ARB.cpl_valid,`ARB.desc_valid};
wire [4:0] r1stall = {axi4.bvalid&&!axi4.bready, axi4.wvalid&&!axi4.wready,
    axi4.awvalid&&!axi4.awready,axi4.rvalid&&!axi4.rready,axi4.arvalid&&!axi4.arready};
wire [15:0] r1sf = dut.sfu_busy ? {7'd0,`SF.spad_valid&&!`SF.spad_ready,
    `SF.outstanding_r!=0 && !`SF.spad_rsp_valid,`SF.div_wait_r,`SF.sqrt_wait_r,
    `SF.draining,`SF.phase_r} : 0;
wire [15:0] r1mat = dut.matrix_busy ? {6'd0,`MAT.read_request_pending && (`MAT.read_outstanding_count==`MAT.MAX_OUTSTANDING_READS),
    `MAT.prefetch_issue_active,`MAT.matrix_overlap_wb_active_r,`MAT.acc_mode_r,
    `MAT.acc_phase_r,`MAT.state_r} : 0;
wire [95:0] r1state = {11'b0,r1stall,dut.dependency_events,r1mat,r1sf,r1mask,16'b0};
reg [95:0] r1prev;
reg [31:0] r1tail,r1head,r1cpl;
longint unsigned r1t;
always @(posedge aclk) begin
    r1t = $time/10;
    if (!aresetn) begin
        r1prev = 'x;
        r1tail = 0; r1head = 0; r1cpl = 0;
    end else begin
        if (r1state !== r1prev) $fdisplay(r1fd,"%0d S %h %h %h %h %h",r1t,r1mask,r1sf,r1mat,dut.dependency_events,r1stall);
        r1prev = r1state;
        if (r1tail != dut.cmdq_tail || r1head != dut.cplq_head || r1cpl != dut.processor_cplq_tail || dut.submit)
            $fdisplay(r1fd,"%0d Q %0d %0d %0d %0d %0d",r1t,dut.cmdq_tail,dut.cplq_head,dut.processor_cplq_tail,dut.submit,dut.cmdq_size);
        r1tail=dut.cmdq_tail; r1head=dut.cplq_head; r1cpl=dut.processor_cplq_tail;
        if (dut.fetch_start) $fdisplay(r1fd,"%0d F",r1t);
        if (dut.desc_done) $fdisplay(r1fd,"%0d D %0d %0d %0d %0d %0d",r1t,dut.desc_task_id,dut.desc_op,dut.desc_wait_mask,dut.desc_signal_mask,dut.desc_clear_mask);
        if (`PD.dispatch_descriptor) $fdisplay(r1fd,"%0d I %0d",r1t,dut.desc_task_id);
        if (dut.launch_valid) $fdisplay(r1fd,"%0d L %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",r1t,
            `PD.launch_task_id,dut.launch_op,dut.launch_m,dut.launch_n,dut.launch_k,dut.launch_length,dut.launch_flags,
            dut.launch_src0,dut.launch_src1,dut.launch_bias_base,dut.launch_dst);
        if (|dut.engine_done || dut.qdma_done) $fdisplay(r1fd,"%0d E %0d",r1t,{dut.qdma_done,dut.engine_done});
        if (dut.cpl_start) $fdisplay(r1fd,"%0d C %0d",r1t,dut.cpl_task_id);
        if (dut.cpl_done) $fdisplay(r1fd,"%0d T %0d",r1t,`PD.dequeue_fire);
        if (dut.dma_start_mux) $fdisplay(r1fd,"%0d M %0d %0d %0d %0d %0d",r1t,dut.qdma_own,dut.dma_store_mux,dut.dma_ext_addr_mux,dut.dma_spad_addr_mux,dut.dma_length_words_mux);
        if (dut.dma_done) $fdisplay(r1fd,"%0d N",r1t);
        if (r1req[6:0]!=0) begin
            $fdisplay(r1fd,"%0d P %h %0d %0d %h %0d %0d %0d",r1t,r1req,`ARB.accept_client,
               `ARB.accept_response,`ARB.accept_is_line ? `ARB.spad_line_wstrb : 16'hf,
               `ARB.spad_banked_valid ? `ARB.spad_banked_addr : `ARB.accept_is_line ? `ARB.spad_line_addr : `ARB.spad_addr,
               `ARB.core_valid ? `ARB.core_addr[3:2] : 0,`ARB.dma_valid ? `ARB.dma_addr[3:2] : 0);
        end
        if (`ARB.rsp_valid) $fdisplay(r1fd,"%0d R %0d %0d",r1t,`ARB.rsp_client,`ARB.rsp_error);
        if (`MAT.banked_read_accept) $fdisplay(r1fd,"%0d A %0d %0d",r1t,
            `MAT.acc_read_issue ? 3 : `MAT.bias_line_issue ? 2 : `MAT.banked_request_is_b ? 1 : 0,`MAT.banked_request_is_prefetch);
        if (`MAT.read_fifo_pop) $fdisplay(r1fd,"%0d B %0d",r1t,`MAT.response_acc ? 3 : `MAT.response_bias ? 2 : `MAT.response_operand_b ? 1 : 0);
        if (`MAT.output_write_accepted) $fdisplay(r1fd,"%0d W",r1t);
        if (dut.engine_done[3]) $fdisplay(r1fd,"%0d H %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",r1t,
            `MAT.k_words_r,`MAT.perf_a_tile_cache_hits,`MAT.perf_tile_forward_hits,`MAT.perf_outstanding_highwater,
            `MAT.perf_prefetch_completed,`MAT.perf_prefetch_overlap_cycles,`MAT.perf_prefetch_wait_cycles,
            `MAT.perf_response_wait_cycles,`MAT.perf_arbiter_stall_cycles,`MAT.perf_writeback_wait_cycles,
            `MAT.perf_fifo_full_cycles,`MAT.perf_state_cycles[9]);
        if (axi4.arvalid&&axi4.arready) $fdisplay(r1fd,"%0d ar %0d %0d %0d %0d",r1t,axi4.arid,axi4.arlen,axi4.arsize,axi4.araddr);
        if (axi4.awvalid&&axi4.awready) $fdisplay(r1fd,"%0d aw %0d %0d %0d %0d",r1t,axi4.awid,axi4.awlen,axi4.awsize,axi4.awaddr);
        if (axi4.rvalid&&axi4.rready) $fdisplay(r1fd,"%0d r %0d %0d %0d",r1t,axi4.rid,axi4.rlast,axi4.rresp);
        if (axi4.wvalid&&axi4.wready) $fdisplay(r1fd,"%0d w %0d %0d",r1t,$countones(axi4.wstrb),axi4.wlast);
        if (axi4.bvalid&&axi4.bready) $fdisplay(r1fd,"%0d b %0d %0d",r1t,axi4.bid,axi4.bresp);
    end
end
// Qualified row statistics only. No internal writes or clock delays.
always @(posedge aclk) if (aresetn) begin
    if (dut.compute_cluster_u.tensor_sfu_u.stream_start)
        $fdisplay(r1fd,"%0d stream %0d",$time/10,dut.compute_cluster_u.tensor_sfu_u.op_mode);
    if (dut.sfu_busy && `SF.is_ln) begin
        if (`SF.spad_valid && !`SF.spad_write)
            $fdisplay(r1fd,"%0d operand %0d %0d %0d",$time/10,`SF.rd_seg,`SF.spad_ready,`SF.spad_addr);
        if (`SF.spad_rsp_valid && `SF.outstanding_r!=0)
            $fdisplay(r1fd,"%0d operand_rsp %0d %0d",$time/10,`SF.rsp_seg,`SF.spad_parity_error);
        if (`SF.phase_r==`SF.P_LN_INV && `SF.div_wait_r && `SF.div_done)
            $fdisplay(r1fd,"%0d statistics",$time/10);
        if (`SF.phase_r==`SF.P_OUT && `SF.sa_free && `SF.out_idx_r<`SF.len18 &&
           (`SF.out_idx_r==0 || `SF.rsp_count_r<`SF.rd_total_r))
            $fdisplay(r1fd,"%0d candidate %0d %0d",$time/10,`SF.out_advance,`SF.rsp_count_r<`SF.rd_total_r);
        if (`SF.wr_fire) $fdisplay(r1fd,"%0d output_ln %0d",$time/10,`SF.spad_addr);
    end
end
