// Reactive AXI4 slave control item: configures backpressure, OoO RID return,
// SLVERR/DECERR injection (by word address or ARID), and optional DDR load/read.
typedef enum bit [1:0] {
    AXI4_SLV_CFG       = 2'd0,
    AXI4_SLV_WRITE_MEM = 2'd1,
    AXI4_SLV_READ_MEM  = 2'd2
} ai_axi4_slave_cmd_e;

class ai_axi4_slave_item extends uvm_sequence_item;
    rand ai_axi4_slave_cmd_e cmd;

    // Reactive timing & OoO knobs
    rand int unsigned arready_gap;
    rand int unsigned awready_gap;
    rand int unsigned read_gap;
    rand int unsigned wready_gap;
    rand bit          jitter_enable;
    rand bit          ooo_read_enable;

    // Error injection knobs (-1 disables)
    int          inject_read_error_word;
    int          inject_write_error_word;
    int          inject_read_error_id;
    bit [1:0]    inject_read_resp_code;
    bit [1:0]    inject_write_resp_code;
    bit          allow_m_axi_error;

    // Direct DDR backing-store access
    int unsigned mem_word_addr;
    bit [31:0]   mem_wdata;
    bit [31:0]   mem_rdata;
    int          ooo_read_swaps;

    constraint c_reasonable_gaps {
        arready_gap inside {[0:3]};
        awready_gap inside {[0:3]};
        read_gap    inside {[0:3]};
        wready_gap  inside {[0:3]};
    }

    `uvm_object_utils_begin(ai_axi4_slave_item)
        `uvm_field_enum(ai_axi4_slave_cmd_e, cmd, UVM_DEFAULT)
        `uvm_field_int(arready_gap, UVM_DEFAULT)
        `uvm_field_int(awready_gap, UVM_DEFAULT)
        `uvm_field_int(read_gap, UVM_DEFAULT)
        `uvm_field_int(wready_gap, UVM_DEFAULT)
        `uvm_field_int(jitter_enable, UVM_DEFAULT)
        `uvm_field_int(ooo_read_enable, UVM_DEFAULT)
        `uvm_field_int(inject_read_error_word, UVM_DEFAULT)
        `uvm_field_int(inject_write_error_word, UVM_DEFAULT)
        `uvm_field_int(inject_read_error_id, UVM_DEFAULT)
        `uvm_field_int(inject_read_resp_code, UVM_DEFAULT)
        `uvm_field_int(inject_write_resp_code, UVM_DEFAULT)
        `uvm_field_int(allow_m_axi_error, UVM_DEFAULT)
        `uvm_field_int(mem_word_addr, UVM_DEFAULT)
        `uvm_field_int(mem_wdata, UVM_DEFAULT)
        `uvm_field_int(mem_rdata, UVM_DEFAULT)
        `uvm_field_int(ooo_read_swaps, UVM_DEFAULT)
    `uvm_object_utils_end

    function new(string name = "ai_axi4_slave_item");
        super.new(name);
        cmd                     = AXI4_SLV_CFG;
        arready_gap             = 0;
        awready_gap             = 0;
        read_gap                = 1;
        wready_gap              = 0;
        jitter_enable           = 1'b0;
        ooo_read_enable         = 1'b0;
        inject_read_error_word  = -1;
        inject_write_error_word = -1;
        inject_read_error_id    = -1;
        inject_read_resp_code   = 2'b10; // SLVERR
        inject_write_resp_code  = 2'b10; // SLVERR
        allow_m_axi_error       = 1'b0;
    endfunction
endclass
