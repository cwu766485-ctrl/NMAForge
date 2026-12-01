// Complete UVM RAL model for rtl/control/axi_lite/ai_accel_regs.v (ABI v7.4).
// Supports standard uvm_reg_hw_reset_seq and uvm_reg_bit_bash_seq as well as
// register-level system sequences.

class ai_simple_uvm_reg extends uvm_reg;
    `uvm_object_utils(ai_simple_uvm_reg)
    rand uvm_reg_field value;

    int unsigned width_bits;
    string       access_mode;
    bit [31:0]   reset_val;
    bit          is_volatile;

    function new(string name = "ai_simple_uvm_reg", int unsigned n_bits = 32);
        super.new(name, n_bits, UVM_NO_COVERAGE);
        width_bits  = 32;
        access_mode = "RW";
        reset_val   = 32'd0;
        is_volatile = 1'b0;
    endfunction

    function void configure_field(int unsigned width, string access, bit [31:0] rst, bit vol = 1'b0);
        width_bits  = width;
        access_mode = access;
        reset_val   = rst;
        is_volatile = vol;
    endfunction

    virtual function void build();
        value = uvm_reg_field::type_id::create("value");
        value.configure(this, width_bits, 0, access_mode, is_volatile, reset_val, 1, (access_mode != "RO"), 1);
    endfunction
endclass

class ai_ctrl_reg extends uvm_reg;
    `uvm_object_utils(ai_ctrl_reg)
    rand uvm_reg_field start;
    rand uvm_reg_field irq_enable;
    function new(string name = "CTRL"); super.new(name, 32, UVM_NO_COVERAGE); endfunction
    virtual function void build();
        start      = uvm_reg_field::type_id::create("start");
        irq_enable = uvm_reg_field::type_id::create("irq_enable");
        start.configure     (this, 1, 0, "WO", 1, 1'b0, 1, 1, 0);
        irq_enable.configure(this, 1, 1, "RW", 0, 1'b0, 1, 1, 0);
    endfunction
endclass

class ai_status_reg extends uvm_reg;
    `uvm_object_utils(ai_status_reg)
    uvm_reg_field      busy;
    rand uvm_reg_field done;
    rand uvm_reg_field error;
    function new(string name = "STATUS"); super.new(name, 32, UVM_NO_COVERAGE); endfunction
    virtual function void build();
        busy  = uvm_reg_field::type_id::create("busy");
        done  = uvm_reg_field::type_id::create("done");
        error = uvm_reg_field::type_id::create("error");
        busy.configure (this, 1, 0, "RO",  1, 1'b0, 1, 0, 0);
        done.configure (this, 1, 1, "W1C", 1, 1'b0, 1, 1, 0);
        error.configure(this, 1, 2, "W1C", 1, 1'b0, 1, 1, 0);
    endfunction
endclass

class ai_quant_reg extends uvm_reg;
    `uvm_object_utils(ai_quant_reg)
    rand uvm_reg_field scale_shift;
    rand uvm_reg_field activation;
    function new(string name = "QUANT"); super.new(name, 32, UVM_NO_COVERAGE); endfunction
    virtual function void build();
        scale_shift = uvm_reg_field::type_id::create("scale_shift");
        activation  = uvm_reg_field::type_id::create("activation");
        scale_shift.configure(this, 5, 0, "RW", 0, 5'd0, 1, 1, 0);
        activation.configure (this, 2, 5, "RW", 0, 2'd0, 1, 1, 0);
    endfunction
endclass

class ai_dma_ctrl_reg extends uvm_reg;
    `uvm_object_utils(ai_dma_ctrl_reg)
    rand uvm_reg_field start;
    rand uvm_reg_field store;
    function new(string name = "DMA_CTRL"); super.new(name, 32, UVM_NO_COVERAGE); endfunction
    virtual function void build();
        start = uvm_reg_field::type_id::create("start");
        store = uvm_reg_field::type_id::create("store");
        start.configure(this, 1, 0, "WO", 1, 1'b0, 1, 1, 0);
        store.configure(this, 1, 1, "RW", 0, 1'b0, 1, 1, 0);
    endfunction
endclass

class ai_dma_cfg_reg extends uvm_reg;
    `uvm_object_utils(ai_dma_cfg_reg)
    rand uvm_reg_field gather_enable;
    uvm_reg_field      wide_cap;
    rand uvm_reg_field read_outstanding;
    function new(string name = "DMA_CFG"); super.new(name, 32, UVM_NO_COVERAGE); endfunction
    virtual function void build();
        gather_enable    = uvm_reg_field::type_id::create("gather_enable");
        wide_cap         = uvm_reg_field::type_id::create("wide_cap");
        read_outstanding = uvm_reg_field::type_id::create("read_outstanding");
        gather_enable.configure   (this, 1, 0, "RW", 0, 1'b0, 1, 1, 0);
        wide_cap.configure        (this, 1, 1, "RO", 0, 1'b1, 1, 0, 0);
        read_outstanding.configure(this, 3, 8, "RW", 0, 3'd4, 1, 1, 0);
    endfunction
endclass

class ai_accel_reg_block extends uvm_reg_block;
    `uvm_object_utils(ai_accel_reg_block)

    // Direct compute & status
    rand ai_ctrl_reg       CTRL;
    rand ai_status_reg     STATUS;
    rand ai_simple_uvm_reg OP, SRC0, SRC1, DST, LENGTH, M, N, K;
    rand ai_quant_reg      QUANT;
    ai_simple_uvm_reg      RESULT, ERROR, CYCLES, ELEMENTS;
    rand ai_simple_uvm_reg IRQ_STATUS, IRQ_ENABLE;
    ai_simple_uvm_reg      VERSION, CAP;

    // Queues & control
    rand ai_simple_uvm_reg CMD_BASE, CMD_HI, CMD_SIZE, CMD_HEAD, CMD_TAIL, CMD_CTRL;
    rand ai_simple_uvm_reg CPL_BASE, CPL_HI, CPL_SIZE, CPL_TAIL, CPL_HEAD;
    ai_simple_uvm_reg      QUEUE_STATUS;
    rand ai_simple_uvm_reg DOORBELL, ABORT, WATCHDOG;

    // DMA
    rand ai_dma_ctrl_reg   DMA_CTRL;
    rand ai_status_reg     DMA_STATUS;
    rand ai_simple_uvm_reg DMA_EXT, DMA_EXT_HI, DMA_SPAD, DMA_LEN;
    ai_simple_uvm_reg      DMA_ERROR;
    rand ai_simple_uvm_reg DMA_ROW_WORDS, DMA_ROW_COUNT, DMA_EXT_STRIDE, DMA_SPAD_STRIDE;
    rand ai_dma_cfg_reg    DMA_CFG;
    rand ai_simple_uvm_reg DMA_GATHER_INDEX;

    // Protection regions & post-op
    rand ai_simple_uvm_reg R0_BASE, R0_LIMIT, R0_PERM;
    rand ai_simple_uvm_reg R1_BASE, R1_LIMIT, R1_PERM;
    rand ai_simple_uvm_reg R2_BASE, R2_LIMIT, R2_PERM;
    rand ai_simple_uvm_reg R3_BASE, R3_LIMIT, R3_PERM;
    rand ai_simple_uvm_reg BIAS_BASE, POST_CTRL;

    // Tile pipeline
    rand ai_simple_uvm_reg TILE_CTRL, TILE_COUNT;
    rand ai_simple_uvm_reg TILE_EXT_IN, TILE_EXT_OUT, TILE_EXT_IN_HI, TILE_EXT_OUT_HI;
    rand ai_simple_uvm_reg TILE_EXT_IN_STRIDE, TILE_EXT_OUT_STRIDE;
    rand ai_simple_uvm_reg TILE_BUF0, TILE_BUF1, TILE_IN_WORDS, TILE_OUT_WORDS, TILE_OUT_OFFSET;

    // Performance & capability
    ai_simple_uvm_reg      PERF_TOTAL, PERF_DMA, PERF_COMPUTE, PERF_OVERLAP, PERF_STALL, TILE_COMPLETED;
    ai_simple_uvm_reg      SPAD_INFO, EVENT_STATUS;
    rand ai_simple_uvm_reg PERF_CTRL;
    ai_simple_uvm_reg      PERF_MATRIX_CYCLES, PERF_MATRIX_MAC_CYCLES, PERF_MATRIX_BANKED_STALL;
    ai_simple_uvm_reg      PERF_DMA_READ_BYTES, PERF_DMA_WRITE_BYTES;
    ai_simple_uvm_reg      PERF_DMA_AR_COUNT, PERF_DMA_AW_COUNT, PERF_DMA_RD_STATE, PERF_DMA_R_STALL;
    ai_simple_uvm_reg      ABI_INFO, ERROR_INFO, CAP2;

    uvm_reg_map axil_map;
    bit [31:0]  spad_bytes_cfg;

    function new(string name = "ai_accel_reg_block");
        super.new(name, UVM_NO_COVERAGE);
        spad_bytes_cfg = 32'd524288;
    endfunction

    protected function ai_simple_uvm_reg make_reg(
        string       name,
        bit [31:0]   offset,
        int unsigned width,
        string       access,
        bit [31:0]   rst = 32'd0,
        bit          vol = 1'b0,
        bit          skip_bit_bash = 1'b0
    );
        ai_simple_uvm_reg r;
        string map_access;
        r = ai_simple_uvm_reg::type_id::create(name);
        r.configure(this, null, "");
        r.configure_field(width, access, rst, vol);
        r.build();
        map_access = (access == "RO") ? "RO" : "RW";
        axil_map.add_reg(r, offset, map_access);
        if (skip_bit_bash || (access == "RO")) begin
            uvm_resource_db#(bit)::set({"REG::", r.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
            if (skip_bit_bash)
                uvm_resource_db#(bit)::set({"REG::", r.get_full_name()}, "NO_REG_ACCESS_TEST", 1, this);
        end
        return r;
    endfunction

    virtual function void build();
        axil_map = create_map("axil_map", 'h0, 4, UVM_LITTLE_ENDIAN, 1);

        CTRL = ai_ctrl_reg::type_id::create("CTRL");
        CTRL.configure(this, null, "");
        CTRL.build();
        axil_map.add_reg(CTRL, 'h000, "RW");
        uvm_resource_db#(bit)::set({"REG::", CTRL.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
        uvm_resource_db#(bit)::set({"REG::", CTRL.get_full_name()}, "NO_REG_ACCESS_TEST", 1, this);

        STATUS = ai_status_reg::type_id::create("STATUS");
        STATUS.configure(this, null, "");
        STATUS.build();
        axil_map.add_reg(STATUS, 'h004, "RW");

        OP     = make_reg("OP",     'h008,  8, "RW");
        SRC0   = make_reg("SRC0",   'h00c, 32, "RW");
        SRC1   = make_reg("SRC1",   'h010, 32, "RW");
        DST    = make_reg("DST",    'h014, 32, "RW");
        LENGTH = make_reg("LENGTH", 'h018, 16, "RW");
        M      = make_reg("M",      'h01c, 16, "RW");
        N      = make_reg("N",      'h020, 16, "RW");
        K      = make_reg("K",      'h024, 16, "RW");

        QUANT = ai_quant_reg::type_id::create("QUANT");
        QUANT.configure(this, null, "");
        QUANT.build();
        axil_map.add_reg(QUANT, 'h028, "RW");

        RESULT     = make_reg("RESULT",     'h02c, 32, "RO",  32'd0, 1'b1);
        ERROR      = make_reg("ERROR",      'h030,  4, "RO",  32'd0, 1'b1);
        CYCLES     = make_reg("CYCLES",     'h034, 32, "RO",  32'd0, 1'b1);
        ELEMENTS   = make_reg("ELEMENTS",   'h038, 32, "RO",  32'd0, 1'b1);
        IRQ_STATUS = make_reg("IRQ_STATUS", 'h03c,  1, "W1C", 32'd0, 1'b1);
        IRQ_ENABLE = make_reg("IRQ_ENABLE", 'h040,  1, "RW");
        VERSION    = make_reg("VERSION",    'h044, 32, "RO",  32'h1000_000a, 1'b0);
        CAP        = make_reg("CAP",        'h048, 32, "RO",  32'h001f_ff17, 1'b0);

        CMD_BASE     = make_reg("CMD_BASE",     'h080, 32, "RW");
        CMD_HI       = make_reg("CMD_HI",       'h084, 32, "RW");
        CMD_SIZE     = make_reg("CMD_SIZE",     'h088, 32, "RW");
        CMD_HEAD     = make_reg("CMD_HEAD",     'h08c, 32, "RW", 32'd0, 1'b1, 1'b1);
        CPL_BASE     = make_reg("CPL_BASE",     'h090, 32, "RW");
        CPL_HI       = make_reg("CPL_HI",       'h094, 32, "RW");
        CPL_SIZE     = make_reg("CPL_SIZE",     'h098, 32, "RW");
        CPL_TAIL     = make_reg("CPL_TAIL",     'h09c, 32, "RW", 32'd0, 1'b1, 1'b1);
        DOORBELL     = make_reg("DOORBELL",     'h0a0,  1, "WO", 32'd0, 1'b1, 1'b1);
        ABORT        = make_reg("ABORT",        'h0a4,  1, "WO", 32'd0, 1'b1, 1'b1);
        WATCHDOG     = make_reg("WATCHDOG",     'h0a8, 32, "RW");
        CMD_CTRL     = make_reg("CMD_CTRL",     'h0ac,  2, "RW");

        DMA_CTRL = ai_dma_ctrl_reg::type_id::create("DMA_CTRL");
        DMA_CTRL.configure(this, null, "");
        DMA_CTRL.build();
        axil_map.add_reg(DMA_CTRL, 'h0b0, "RW");
        uvm_resource_db#(bit)::set({"REG::", DMA_CTRL.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
        uvm_resource_db#(bit)::set({"REG::", DMA_CTRL.get_full_name()}, "NO_REG_ACCESS_TEST", 1, this);

        DMA_STATUS = ai_status_reg::type_id::create("DMA_STATUS");
        DMA_STATUS.configure(this, null, "");
        DMA_STATUS.build();
        axil_map.add_reg(DMA_STATUS, 'h0b4, "RW");

        DMA_EXT      = make_reg("DMA_EXT",      'h0b8, 32, "RW");
        DMA_SPAD     = make_reg("DMA_SPAD",     'h0bc, 32, "RW");
        DMA_LEN      = make_reg("DMA_LEN",      'h0c0, 16, "RW");
        DMA_ERROR    = make_reg("DMA_ERROR",    'h0c4,  4, "RO", 32'd0, 1'b1);
        CMD_TAIL     = make_reg("CMD_TAIL",     'h0c8, 32, "RW");
        CPL_HEAD     = make_reg("CPL_HEAD",     'h0cc, 32, "RW");
        QUEUE_STATUS = make_reg("QUEUE_STATUS", 'h0d0,  4, "RO", 32'd0, 1'b1);

        R0_BASE  = make_reg("R0_BASE",  'h0d4, 32, "RW");
        R0_LIMIT = make_reg("R0_LIMIT", 'h0d8, 32, "RW");
        R0_PERM  = make_reg("R0_PERM",  'h0dc,  4, "RW");
        R1_BASE  = make_reg("R1_BASE",  'h0e0, 32, "RW");
        R1_LIMIT = make_reg("R1_LIMIT", 'h0e4, 32, "RW");
        R1_PERM  = make_reg("R1_PERM",  'h0e8,  4, "RW");
        R2_BASE  = make_reg("R2_BASE",  'h0ec, 32, "RW");
        R2_LIMIT = make_reg("R2_LIMIT", 'h0f0, 32, "RW");
        R2_PERM  = make_reg("R2_PERM",  'h0f4,  4, "RW");
        R3_BASE  = make_reg("R3_BASE",  'h0f8, 32, "RW");
        R3_LIMIT = make_reg("R3_LIMIT", 'h0fc, 32, "RW");
        R3_PERM  = make_reg("R3_PERM",  'h100,  4, "RW");

        DMA_ROW_WORDS   = make_reg("DMA_ROW_WORDS",   'h104, 16, "RW");
        DMA_ROW_COUNT   = make_reg("DMA_ROW_COUNT",   'h108, 16, "RW");
        DMA_EXT_STRIDE  = make_reg("DMA_EXT_STRIDE",  'h10c, 32, "RW");
        DMA_SPAD_STRIDE = make_reg("DMA_SPAD_STRIDE", 'h110, 32, "RW");
        BIAS_BASE       = make_reg("BIAS_BASE",       'h114, 32, "RW");
        POST_CTRL       = make_reg("POST_CTRL",       'h118,  1, "RW");

        TILE_CTRL           = make_reg("TILE_CTRL",           'h120,  1, "WO", 32'd0, 1'b1, 1'b1);
        TILE_COUNT          = make_reg("TILE_COUNT",          'h124, 16, "RW");
        TILE_EXT_IN         = make_reg("TILE_EXT_IN",         'h128, 32, "RW");
        TILE_EXT_OUT        = make_reg("TILE_EXT_OUT",        'h12c, 32, "RW");
        TILE_EXT_IN_STRIDE  = make_reg("TILE_EXT_IN_STRIDE",  'h130, 32, "RW");
        TILE_EXT_OUT_STRIDE = make_reg("TILE_EXT_OUT_STRIDE", 'h134, 32, "RW");
        TILE_BUF0           = make_reg("TILE_BUF0",           'h138, 32, "RW");
        TILE_BUF1           = make_reg("TILE_BUF1",           'h13c, 32, "RW");
        TILE_IN_WORDS       = make_reg("TILE_IN_WORDS",       'h140, 16, "RW");
        TILE_OUT_WORDS      = make_reg("TILE_OUT_WORDS",      'h144, 16, "RW");
        TILE_OUT_OFFSET     = make_reg("TILE_OUT_OFFSET",     'h148, 32, "RW");

        PERF_TOTAL     = make_reg("PERF_TOTAL",     'h14c, 32, "RO", 32'd0, 1'b1);
        PERF_DMA       = make_reg("PERF_DMA",       'h150, 32, "RO", 32'd0, 1'b1);
        PERF_COMPUTE   = make_reg("PERF_COMPUTE",   'h154, 32, "RO", 32'd0, 1'b1);
        PERF_OVERLAP   = make_reg("PERF_OVERLAP",   'h158, 32, "RO", 32'd0, 1'b1);
        PERF_STALL     = make_reg("PERF_STALL",     'h15c, 32, "RO", 32'd0, 1'b1);
        TILE_COMPLETED = make_reg("TILE_COMPLETED", 'h160, 16, "RO", 32'd0, 1'b1);
        SPAD_INFO      = make_reg("SPAD_INFO",      'h164, 32, "RO", spad_bytes_cfg, 1'b0);
        EVENT_STATUS   = make_reg("EVENT_STATUS",   'h168, 16, "RO", 32'd0, 1'b1);

        DMA_CFG = ai_dma_cfg_reg::type_id::create("DMA_CFG");
        DMA_CFG.configure(this, null, "");
        DMA_CFG.build();
        axil_map.add_reg(DMA_CFG, 'h16c, "RW");

        DMA_GATHER_INDEX         = make_reg("DMA_GATHER_INDEX",         'h170, 32, "RW");
        PERF_CTRL                = make_reg("PERF_CTRL",                'h174,  1, "WO", 32'd0, 1'b1, 1'b1);
        PERF_MATRIX_CYCLES       = make_reg("PERF_MATRIX_CYCLES",       'h178, 32, "RO", 32'd0, 1'b1);
        PERF_MATRIX_MAC_CYCLES   = make_reg("PERF_MATRIX_MAC_CYCLES",   'h17c, 32, "RO", 32'd0, 1'b1);
        PERF_MATRIX_BANKED_STALL = make_reg("PERF_MATRIX_BANKED_STALL", 'h180, 32, "RO", 32'd0, 1'b1);
        PERF_DMA_READ_BYTES      = make_reg("PERF_DMA_READ_BYTES",      'h184, 32, "RO", 32'd0, 1'b1);
        PERF_DMA_WRITE_BYTES     = make_reg("PERF_DMA_WRITE_BYTES",     'h188, 32, "RO", 32'd0, 1'b1);
        PERF_DMA_AR_COUNT        = make_reg("PERF_DMA_AR_COUNT",        'h18c, 32, "RO", 32'd0, 1'b1);
        PERF_DMA_AW_COUNT        = make_reg("PERF_DMA_AW_COUNT",        'h190, 32, "RO", 32'd0, 1'b1);
        PERF_DMA_RD_STATE        = make_reg("PERF_DMA_RD_STATE",        'h194,  6, "RO", 32'd0, 1'b1);
        PERF_DMA_R_STALL         = make_reg("PERF_DMA_R_STALL",         'h198, 32, "RO", 32'd0, 1'b1);
        DMA_EXT_HI               = make_reg("DMA_EXT_HI",               'h19c, 32, "RW");
        ABI_INFO                 = make_reg("ABI_INFO",                 'h1a0, 32, "RO", 32'h1040_0407, 1'b0);
        ERROR_INFO               = make_reg("ERROR_INFO",               'h1a4,  8, "RO", 32'd0, 1'b1);
        CAP2                     = make_reg("CAP2",                     'h1a8, 32, "RO", 32'h0000_0fff, 1'b0);
        TILE_EXT_IN_HI           = make_reg("TILE_EXT_IN_HI",           'h1ac, 32, "RW");
        TILE_EXT_OUT_HI          = make_reg("TILE_EXT_OUT_HI",          'h1b0, 32, "RW");

        lock_model();
    endfunction
endclass
