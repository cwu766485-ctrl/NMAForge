`timescale 1ns/1ps

// Independent Sequence Intent Bus for NMAForge CCL UVM v1.8.1.
// Publishes immutable sequence intents in exact sequencer grant order
// (after start_item, before finish_item) for Level 1 Command Integrity.
package ccl_stimulus_pkg;
    typedef struct {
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
        longint unsigned publish_time;
    } ccl_intent_t;

    longint unsigned g_next_id = 1000;
    ccl_intent_t     intent_q[$];
    int unsigned     total_published = 0;

    function automatic longint unsigned next_id();
        longint unsigned id = g_next_id;
        g_next_id++;
        return id;
    endfunction

    function automatic void publish_intent(
        longint unsigned intent_id,
        bit              expect_accept,
        bit [7:0]        op,
        bit [31:0]       src0, src1, dst,
        bit [15:0]       length, m, n, k,
        bit [4:0]        shift,
        bit [1:0]        activation,
        bit [31:0]       bias_base,
        bit              bias_enable,
        bit [7:0]        flags,
        bit [31:0]       aux0,
        bit [31:0]       src0_stride, src1_stride, dst_stride,
        bit [31:0]       instance_count,
        bit [31:0]       watchdog
    );
        ccl_intent_t rec;
        rec.intent_id      = intent_id;
        rec.expect_accept  = expect_accept;
        rec.op             = op;
        rec.src0           = src0;
        rec.src1           = src1;
        rec.dst            = dst;
        rec.length         = length;
        rec.m              = m;
        rec.n              = n;
        rec.k              = k;
        rec.shift          = shift;
        rec.activation     = activation;
        rec.bias_base      = bias_base;
        rec.bias_enable    = bias_enable;
        rec.flags          = flags;
        rec.aux0           = aux0;
        rec.src0_stride    = src0_stride;
        rec.src1_stride    = src1_stride;
        rec.dst_stride     = dst_stride;
        rec.instance_count = instance_count;
        rec.watchdog       = watchdog;
        rec.publish_time   = $time;
        intent_q.push_back(rec);
        total_published++;
    endfunction

    function automatic void clear();
        g_next_id = 1000;
        intent_q.delete();
        total_published = 0;
    endfunction
endpackage
