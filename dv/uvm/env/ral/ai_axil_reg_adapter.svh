// UVM RAL bus adapter translating uvm_reg_bus_op <-> ai_axil_item.
class ai_axil_reg_adapter extends uvm_reg_adapter;
    `uvm_object_utils(ai_axil_reg_adapter)

    function new(string name = "ai_axil_reg_adapter");
        super.new(name);
        supports_byte_enable = 1'b0;
        provides_responses   = 1'b0;
    endfunction

    virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
        ai_axil_item item = ai_axil_item::type_id::create("ral_axil_item");
        item.is_write = (rw.kind == UVM_WRITE);
        item.addr     = rw.addr[31:0];
        item.data     = rw.data[31:0];
        item.strb     = 4'hF;
        return item;
    endfunction

    virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
        ai_axil_item item;
        if (!$cast(item, bus_item)) begin
            `uvm_fatal("RAL_CAST", "ai_axil_reg_adapter expected ai_axil_item")
        end
        rw.kind   = item.is_write ? UVM_WRITE : UVM_READ;
        rw.addr   = item.addr;
        rw.data   = item.is_write ? item.data : item.rdata;
        rw.status = (item.resp == 2'b00) ? UVM_IS_OK : UVM_NOT_OK;
    endfunction
endclass
