# Formal verification entry point

This folder is intentionally separate from UVM: simulation demonstrates chosen
traces; formal proves control properties for all legal traces under explicit
AXI assumptions.  The first proof scope is block/control-plane oriented:

- AXI valid payload stability while READY is low;
- DMA 4 KiB boundary, RID/RLAST and BID ownership;
- CMDQ/CPLQ monotonic pointers and four-word completion commit;
- scratchpad control-plane forward progress and reset recovery.

`ai_accel_formal_properties.sv` is a property checklist/template, not evidence
of a completed proof. The runnable VC Formal harnesses are kept next to the
blocks they prove:

| Scope | Harness |
|---|---|
| Parallel dispatcher | [`dv/subsystem/tensor_datapath/formal/`](../../subsystem/tensor_datapath/formal/README.md) |
| Command-processor completion ownership | [`dv/block/command_processor/formal/`](../../block/command_processor/formal) |
| SPAD arbiter decode and fairness | [`dv/block/spad_arbiter/formal/`](../../block/spad_arbiter/formal) |
| Matrix FSM guards, overlap, GEMV requests | [`dv/block/compute/matrix/formal/`](../../block/compute/matrix/formal) |
| BF16/FP16 dot core | [`dv/block/compute/fp/formal/`](../../block/compute/fp/formal/README.md) |
| Experimental dual-clock FIFO data hold | [`dv/block/cdc/formal/`](../../block/cdc/formal) |

Proof results and the RTL they apply to are summarized in the
[product baseline](../../../docs/PRODUCT_BASELINE.md).
