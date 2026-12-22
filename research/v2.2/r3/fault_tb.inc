always @(posedge aclk) if(aresetn && nma_sw_dpi_pkg::r3_armed)begin
    if(dut.compute_cluster_u.tensor_sfu_u.stream_start)begin
        nma_sw_dpi_pkg::r3_row++;
        nma_sw_dpi_pkg::r3_writes=0;
    end
    nma_sw_dpi_pkg::r3_phase=dut.compute_cluster_u.tensor_sfu_u.stream_u.phase_r;
    if(dut.compute_cluster_u.tensor_sfu_u.stream_u.wr_fire)nma_sw_dpi_pkg::r3_writes++;
    if(dut.core_abort && dut.sfu_busy)begin
        nma_sw_dpi_pkg::r3_hit++;
        $display("[R3_ABORT_EDGE] row=%0d phase=%0d writes=%0d",nma_sw_dpi_pkg::r3_row,nma_sw_dpi_pkg::r3_phase,nma_sw_dpi_pkg::r3_writes);
    end
end
