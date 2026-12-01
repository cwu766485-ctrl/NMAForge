// Hardened AXI4-Lite Monitor (Items 7 & 13):
// - Enforces single-outstanding protocol boundary (flags AW/W/AR overflow rather than silently overwriting)
// - Flags orphan B or R responses without matching request
// - Checks valid-handshake X/Z values via $isunknown()
// - Cleanly handles reset interruption
class ai_axil_monitor extends uvm_component;
    `uvm_component_utils(ai_axil_monitor)
    virtual ai_axil_if vif;
    uvm_analysis_port #(ai_axil_item) ap;

    bit [31:0] write_addr, write_data, read_addr;
    bit [3:0]  write_strb;
    bit        got_aw, got_w, got_ar;
    int unsigned reset_dropped_txns;
    int unsigned xz_checks;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual ai_axil_if)::get(this, "", "axil_vif", vif))
            `uvm_fatal("NOVIF", "ai_axil_monitor requires axil_vif")
    endfunction

    task run_phase(uvm_phase phase);
        ai_axil_item tr;
        forever begin
            @(posedge vif.aclk);
            if (vif.aresetn !== 1'b1) begin
                if (got_aw || got_w || got_ar) reset_dropped_txns++;
                got_aw = 1'b0;
                got_w  = 1'b0;
                got_ar = 1'b0;
            end else begin
                if (vif.awvalid && vif.awready) begin
                    xz_checks++;
                    if ($isunknown(vif.awaddr))
                        `uvm_error("AXIL_XZ_AW", "X/Z detected on accepted AXI-Lite AWADDR")
                    if (got_aw)
                        `uvm_error("AXIL_MON_AW_OVERFLOW", $sformatf(
                            "Second AW accepted while previous write AW=0x%08h is still outstanding", write_addr))
                    write_addr = vif.awaddr;
                    got_aw     = 1'b1;
                end
                if (vif.wvalid && vif.wready) begin
                    xz_checks++;
                    if ($isunknown({vif.wdata, vif.wstrb}))
                        `uvm_error("AXIL_XZ_W", "X/Z detected on accepted AXI-Lite WDATA/WSTRB")
                    if (got_w)
                        `uvm_error("AXIL_MON_W_OVERFLOW", "Second W accepted while previous write W is still outstanding")
                    write_data = vif.wdata;
                    write_strb = vif.wstrb;
                    got_w      = 1'b1;
                end
                if (vif.bvalid && vif.bready) begin
                    xz_checks++;
                    if ($isunknown(vif.bresp))
                        `uvm_error("AXIL_XZ_B", "X/Z detected on accepted AXI-Lite BRESP")
                    if (!got_aw || !got_w) begin
                        `uvm_error("AXIL_MON_ORPHAN_B", $sformatf(
                            "Orphan AXI-Lite B response (got_aw=%0b got_w=%0b bresp=%02b)", got_aw, got_w, vif.bresp))
                    end else begin
                        tr = ai_axil_item::type_id::create("axil_write_seen");
                        tr.is_write = 1'b1;
                        tr.addr     = write_addr;
                        tr.data     = write_data;
                        tr.strb     = write_strb;
                        tr.resp     = vif.bresp;
                        ap.write(tr);
                    end
                    got_aw = 1'b0;
                    got_w  = 1'b0;
                end
                if (vif.arvalid && vif.arready) begin
                    xz_checks++;
                    if ($isunknown(vif.araddr))
                        `uvm_error("AXIL_XZ_AR", "X/Z detected on accepted AXI-Lite ARADDR")
                    if (got_ar)
                        `uvm_error("AXIL_MON_AR_OVERFLOW", $sformatf(
                            "Second AR accepted while previous read AR=0x%08h is still outstanding", read_addr))
                    read_addr = vif.araddr;
                    got_ar    = 1'b1;
                end
                if (vif.rvalid && vif.rready) begin
                    xz_checks++;
                    if ($isunknown({vif.rdata, vif.rresp}))
                        `uvm_error("AXIL_XZ_R", "X/Z detected on accepted AXI-Lite RDATA/RRESP")
                    if (!got_ar) begin
                        `uvm_error("AXIL_MON_ORPHAN_R", $sformatf(
                            "Orphan AXI-Lite R response without outstanding AR (rresp=%02b)", vif.rresp))
                    end else begin
                        tr = ai_axil_item::type_id::create("axil_read_seen");
                        tr.is_write = 1'b0;
                        tr.addr     = read_addr;
                        tr.rdata    = vif.rdata;
                        tr.resp     = vif.rresp;
                        ap.write(tr);
                    end
                    got_ar = 1'b0;
                end
            end
        end
    endtask
endclass
