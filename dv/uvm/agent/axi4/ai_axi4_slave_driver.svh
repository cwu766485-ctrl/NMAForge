// Reactive AXI4 slave driver: applies backpressure, OoO RID return, and
// SLVERR/DECERR injection policies to the AXI4 memory responder via ai_sys_ctrl_if.
class ai_axi4_slave_driver extends uvm_driver #(ai_axi4_slave_item);
    `uvm_component_utils(ai_axi4_slave_driver)
    virtual ai_sys_ctrl_if sys_vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual ai_sys_ctrl_if)::get(this, "", "sys_vif", sys_vif))
            `uvm_fatal("NOSYSVIF", "ai_axi4_slave_driver requires sys_vif")
    endfunction

    task run_phase(uvm_phase phase);
        ai_axi4_slave_item req;
        forever begin
            seq_item_port.get_next_item(req);
            case (req.cmd)
                AXI4_SLV_CFG: begin
                    @(negedge sys_vif.aclk);
                    sys_vif.arready_gap             <= req.arready_gap;
                    sys_vif.awready_gap             <= req.awready_gap;
                    sys_vif.read_gap                <= req.read_gap;
                    sys_vif.wready_gap              <= req.wready_gap;
                    sys_vif.jitter_enable           <= req.jitter_enable;
                    sys_vif.ooo_read_enable         <= req.ooo_read_enable;
                    sys_vif.inject_read_error_word  <= req.inject_read_error_word;
                    sys_vif.inject_write_error_word <= req.inject_write_error_word;
                    sys_vif.inject_read_error_id    <= req.inject_read_error_id;
                    sys_vif.inject_read_resp_code   <= req.inject_read_resp_code;
                    sys_vif.inject_write_resp_code  <= req.inject_write_resp_code;
                    sys_vif.allow_m_axi_error       <= req.allow_m_axi_error;
                    sys_vif.slave_cfg_valid         <= 1'b1;
                    @(posedge sys_vif.aclk);
                    @(negedge sys_vif.aclk);
                    sys_vif.slave_cfg_valid         <= 1'b0;
                    req.ooo_read_swaps = sys_vif.ooo_read_swaps_obs;
                end
                AXI4_SLV_WRITE_MEM: begin
                    @(negedge sys_vif.aclk);
                    sys_vif.ddr_word_addr <= req.mem_word_addr;
                    sys_vif.ddr_wdata     <= req.mem_wdata;
                    sys_vif.ddr_wr_valid  <= 1'b1;
                    @(posedge sys_vif.aclk);
                    @(negedge sys_vif.aclk);
                    sys_vif.ddr_wr_valid  <= 1'b0;
                end
                AXI4_SLV_READ_MEM: begin
                    @(negedge sys_vif.aclk);
                    sys_vif.ddr_word_addr <= req.mem_word_addr;
                    @(posedge sys_vif.aclk);
                    #1;
                    req.mem_rdata      = sys_vif.ddr_rdata;
                    req.ooo_read_swaps = sys_vif.ooo_read_swaps_obs;
                end
            endcase
            seq_item_port.item_done();
        end
    endtask
endclass
