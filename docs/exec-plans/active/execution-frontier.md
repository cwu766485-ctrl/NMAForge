# NMAForge execution frontier

Status: 2026-12-07 · `main` at 9c9c322d (V1.7.1, PR #15) · research branch
`research/nmaforge-v1.7.1-400mhz` at 0fbfc425 · Configuration and results:
[product baseline](../../PRODUCT_BASELINE.md)

## Current baseline

- **V1.7.1 (`main`).** RTL regressions pass. The ASIC configuration
  (`ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0`) is synthesized as a full top and
  closes 250 MHz pre-layout setup at all five corners. These are pre-layout
  results with an ideal clock, not sign-off.
- **250 MHz margin.** An over-constrained run (DC at 3.6 ns, PT at 4.0 ns,
  SVT) gives setup WNS:

  | Corner | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C |
  |---|---:|---:|---:|---:|---:|
  | WNS (ns) | +0.280 | +0.526 | +1.093 | +1.179 | +1.160 |

  The register-to-register WNS is +0.400 ns. Area is 1,712,043 µm², with no
  design-rule violations.
- **Still open on `main`.** Not coverage-closed: `uvm_compute_cluster_regress`
  stops at its 80 % coverage gate. Not formally re-proven. Hold and
  reset-removal are open, because the clock is ideal. LEC, DFT and place and
  route have not been run.

## 400 MHz research line (not for merge)

`research/nmaforge-v1.7.1-400mhz` explores 2.5 ns. It is pushed for record
only and is not merged into `main`.

- **Before the RTL changes.** The netlist passed PT at 2.5 ns (SVT+LVT;
  DC at 2.3 ns) with little margin: ssg −40C WNS +0.045 ns. A PT probe at
  2.3 ns found 12,502 violating endpoints, worst −0.141 ns.
- **Batch 1 (0b814333).** Pipelines SFU normalization and LayerNorm, and
  dispatcher decode. Also fixes the FP16 subnormal conversion in the UVM
  reference model.
- **Batch 2 (0fbfc425).**
  - Registers the Matrix MAC products.
  - Registers the tile geometry.
  - Decouples the Matrix overlap-buffer enable.
  - Registers the SFU repack geometry.
  - Rewrites the protection limit comparison.
- **Verification.** Both batches pass the block, top and UVM gates and
  SpyGlass lint. Batch 1 costs at most +0.15 % in cycles.
- **In progress.** Run `r9_top_2p5ns_margin` synthesizes 0fbfc425 with DC at
  2.3 ns and PT at 2.5 ns. The batch 2 cycle measurement is also running. The
  results go in the [update log](../../project_update_log.md) on the research
  branch.

## Next actions

1. Record the `r9_top_2p5ns_margin` results: setup WNS per corner,
   register-to-register WNS, area and design-rule violations. Then rerun the
   2.3 ns PT probe to list the remaining violating groups.
2. Use those results to decide whether another 400 MHz batch is needed. The
   KV engine and command-processor groups are the next candidates.
3. Bring the FP16 subnormal fix in `ai_accel_reference_model.svh` to `main` as
   a separate small PR. `main` has the same model bug; the RTL is correct.
   This needs owner approval.
4. On `main`, fix or disposition two stale DV gates:
   - The Matrix `product-opcode-mutation-regress` script points to a removed
     source line.
   - The `core-prefetch-handoff-regress` grep expects `array=4`.

   Also disposition the compute-cluster 80 % coverage gate.
5. Before sign-off: floorplan, clock-tree synthesis and hold fixing, a reset
   tree for `aresetn`, post-route STA, LEC, DFT and SAIF-based power. See
   section 9 of the product baseline.

## Open verification work

- DUT code coverage and the functional groups below 100 %.
- VC Formal on every block whose RTL changed in V1.7, including the Matrix
  proofs behind the FSM coverage exclusions.
- FP block suite on V1.7, and the dual-clock CDC/RDC flow if that path continues.

## Definition of done

A step is complete when its command, commit, tool version and result are
recorded in [the update log](../../project_update_log.md) and the product
baseline is updated.

## Earlier records

[Frontier history to 2026-12-04](../archive/EXECUTION_FRONTIER_HISTORY.md) ·
[branch archive](../archive/BRANCH_ARCHIVE_2026-11-25.md) ·
[FP extension history](../archive/FP_EXTENSION_HISTORY.md)
