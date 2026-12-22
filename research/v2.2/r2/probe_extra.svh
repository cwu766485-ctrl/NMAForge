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
