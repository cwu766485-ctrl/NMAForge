    int unsigned r3_row,r3_phase,r3_writes,r3_hit;
    bit r3_armed;
    export "DPI-C" task nma_r3_arm;
    export "DPI-C" task nma_r3_abort_at;
    task automatic nma_r3_arm();
        r3_row=0; r3_hit=0; r3_armed=1;
    endtask
    task automatic nma_r3_abort_at(input int unsigned row,phase,partial,
                                  output int unsigned hit);
        int unsigned resp;
        hit=0;
        for(int i=0;i<5000;i++)begin
            @(negedge g_vsqr.sys_vif.aclk);
            if(r3_row==row && r3_phase==phase && (!partial || r3_writes>=1))begin
                nma_dpi_sv_reg_write('ha4,1,resp);
                repeat(3) @(negedge g_vsqr.sys_vif.aclk);
                hit=(resp==0 && r3_hit==1);
                r3_armed=0;
                return;
            end
        end
        r3_armed=0;
    endtask
