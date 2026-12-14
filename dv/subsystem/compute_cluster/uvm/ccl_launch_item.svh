// One engine launch: the launch fields of ai_accel_compute_cluster.
class ccl_launch_item extends uvm_sequence_item;
    rand bit [7:0]  op;
    rand bit [31:0] src0, src1, dst;
    rand bit [15:0] length, m, n, k;
    rand bit [4:0]  shift;
    rand bit [1:0]  activation;
    rand bit [31:0] bias_base;
    rand bit        bias_enable;
    rand bit [7:0]  flags;
    rand bit [31:0] aux0;
    rand bit [31:0] src0_stride, src1_stride, dst_stride;
    rand bit [31:0] instance_count;
    bit             wait_done = 1'b1;   // driver waits for the engine's done
    int unsigned    abort_after = 0;    // >0: pulse core_abort this many cycles after launch
    int unsigned    reset_after = 0;    // >0: assert aresetn low this many cycles after launch
    int unsigned    reset_cycles = 3;
    bit [31:0]      watchdog = 0;       // watchdog_limit for this launch (0: off)
    longint unsigned intent_id = 0;     // NMAForge CCL UVM v1.8.1 intent tracking
    bit             expect_accept = 1'b1;
    bit             abort_same_edge = 1'b0;
    // filled by the monitor
    int             engine = -1;
    longint unsigned start_time;

    `uvm_object_utils(ccl_launch_item)
    function new(string name = "ccl_launch_item");
        super.new(name);
        instance_count = 1;
    endfunction

    function string convert2string();
        return $sformatf("op=0x%02h eng=%0d src0=0x%08h src1=0x%08h dst=0x%08h len=%0d m=%0d n=%0d k=%0d shift=%0d act=%0d bias=%0d@0x%08h flags=0x%02h aux0=0x%08h str=%0d/%0d/%0d inst=%0d wd=%0d",
            op, engine, src0, src1, dst, length, m, n, k, shift, activation,
            bias_enable, bias_base, flags, aux0, src0_stride, src1_stride, dst_stride,
            instance_count, watchdog);
    endfunction
endclass

// Immutable launch snapshot for Stimulus Integrity Checker (never shares mutable item handles).
class ccl_launch_record extends uvm_object;
    longint unsigned intent_id;
    bit              expect_accept;
    bit [7:0]        op;
    bit [31:0]       src0, src1, dst;
    bit [15:0]       length, m, n, k;
    bit [4:0]        shift;
    bit [1:0]        activation;
    bit [31:0]       bias_base;
    bit              bias_enable;
    bit [7:0]        flags;
    bit [31:0]       aux0;
    bit [31:0]       src0_stride, src1_stride, dst_stride;
    bit [31:0]       instance_count;
    bit [31:0]       watchdog;
    int              engine;
    bit              core_start;
    longint unsigned event_time;

    `uvm_object_utils(ccl_launch_record)
    function new(string name = "ccl_launch_record"); super.new(name); endfunction

    static function ccl_launch_record from_item(ccl_launch_item it);
        ccl_launch_record r = ccl_launch_record::type_id::create("rec");
        r.intent_id      = it.intent_id;
        r.expect_accept  = it.expect_accept;
        r.op             = it.op;
        r.src0           = it.src0;
        r.src1           = it.src1;
        r.dst            = it.dst;
        r.length         = it.length;
        r.m              = it.m;
        r.n              = it.n;
        r.k              = it.k;
        r.shift          = it.shift;
        r.activation     = it.activation;
        r.bias_base      = it.bias_base;
        r.bias_enable    = it.bias_enable;
        r.flags          = it.flags;
        r.aux0           = it.aux0;
        r.src0_stride    = it.src0_stride;
        r.src1_stride    = it.src1_stride;
        r.dst_stride     = it.dst_stride;
        r.instance_count = it.instance_count;
        r.watchdog       = it.watchdog;
        r.engine         = it.engine;
        r.core_start     = 1'b1;
        r.event_time     = $time;
        return r;
    endfunction

    function string convert2string();
        return $sformatf("id=%0d exp_acc=%0b op=0x%02h eng=%0d src0=0x%08h src1=0x%08h dst=0x%08h len=%0d m=%0d n=%0d k=%0d",
            intent_id, expect_accept, op, engine, src0, src1, dst, length, m, n, k);
    endfunction
endclass

// One engine completion, observed on engine_done.
class ccl_done_item extends uvm_sequence_item;
    int          engine;
    bit          error;
    bit [3:0]    error_code;
    bit [31:0]   result, cycles, elements;
    longint unsigned done_time;
    longint unsigned edge_n;     // responder edge count when observed
    bit [6:0]    busy;           // abort items: engines busy at the abort
    `uvm_object_utils(ccl_done_item)
    function new(string name = "ccl_done_item"); super.new(name); endfunction
endclass
