# V1.11 RC2 timing closure

The target is a single-clock 128 KiB/100 MHz full ZU15EG PS+PL design, CNM=0,
Matrix B Cache=0, burst=32, 16×16 Matrix, ILA on. The 512 KiB ASIC profile and
frozen V1.10 remain separate source baselines. The original 75 MHz debug RC1
passed routed timing and is preserved byte-for-byte.

## Actual reference implementations

See `timing_runs.csv`. Prior 100 MHz placement and route at the older RTL
snapshot completed with WNS −0.655 ns; a real post-route AggressiveExplore run
improved that to −0.470 ns. It still has 12,094 failing setup endpoints. The
reported hold slack is 0.000 ns, with zero hold-failing endpoints. The current
writeback-pipeline RTL synthesis estimate was −0.477 ns; it is a different
snapshot and stage. Its earlier route was incomplete. The R1 rerun uses the
same verified datapath source with a serial build and explicit two-thread
budget, AltSpreadLogic_high placement, Explore physical optimization, Default
routing, fresh checkpoints and a distinct directory.

The source hash column is SHA256 of the sorted RTL relative paths, NUL separators
and per-file SHA256 bytes. This identifies the RTL tree. Board and software
release manifests additionally verify the complete implementation inputs and
actual artifacts. `private_stage/` denotes the builder's local native Windows
staging area. Empty data fields are unmeasured or unavailable.

## Current RC2 R1

The new run was launched on 2026-12-20 with source commit `1707888`. Previous
source comparison found identical RTL to `c665128b`. The independent old-DCP
collector first encountered an argument-order failure. The log was preserved;
the corrected collector runs after the active implementation to avoid two
concurrent Vivado jobs. `monitor_implementation.ps1` records resource and
routing evidence every five minutes. It does not terminate a run based on log
silence. The R1 full routed result is pending, and release gates are open.

At 17:22 CST the fresh two-thread R1 product and board synthesis finished.
The full board synthesis reproduced the prior estimate exactly: WNS −0.477 ns,
TNS −75.894 ns, 312 setup-failing endpoints. The actual Vivado run properties
read back AltSpreadLogic_high, physical optimization enabled, Explore and
Default. Implementation started at 17:22:42; final routed evidence is pending.

The original R1 implementation was deliberately stopped at 17:53 after an
actual legacy GEMV regression exposed a nonlocal accumulator dependency in
simulation. This stop was a source-correctness decision, independent of log
silence. Its opt checkpoint, synthesis timing, partial placement log and
monitor history are retained. No routed result was produced. The corrected
RTL passes the original failing seed, focused core checks and top smoke. The
next physical implementation will use that corrected source in a new directory
with the same two-thread serial strategy. The independent RC1b A53 rebuild
against the existing timing-closed 75 MHz XSA was launched after R1 exited.

The corrected physical source is frozen at `51a28a9a` (RTL fix `50ad4173`).
The single native run began at 18:01 CST with the corrected old-DCP diagnostic
collector followed by the same clean board implementation. The independent
75 MHz RC1b offline release passed before the new physical run. No 100 MHz
release claim is made from the previous incomplete placement.

### Older routed path collection

The corrected serial diagnostic completed with actual Vivado exit 0 at 18:14.
It enumerated 12,094 unique failing setup endpoints with a 20,000-path cap,
matching the report's authoritative setup failing-endpoint count; the hold
sample contains zero violations. The detailed setup100, hold50, congestion,
fanout, methodology, route and DRC reports and worst-20 CSV remain in the local
R1 evidence. The five largest setup groups by sampled negative-slack sum are:

| Source | Destination / pin | Unique endpoints | Worst ns | Negative sum ns |
|---|---|---:|---:|---:|
| Matrix core | DMA CE | 3,611 | -0.461 | -624.338 |
| Matrix core | Matrix core CE | 2,277 | -0.464 | -352.497 |
| Matrix core | MAC array D | 2,204 | -0.451 | -268.178 |
| Matrix core | MAC array CE | 2,790 | -0.303 | -229.668 |
| Matrix core | Matrix core D | 525 | -0.445 | -74.855 |

The single worst path is Matrix accumulator to SPAD RAMB36E2 data input:
32 logic levels, 2.774 ns logic and 7.087 ns route delay (71.869%), WNS
−0.470 ns. The old design also reports a 20,224-load accumulator control
register and 10,251-load matrix overlap launch network. These observations
motivate the already-integrated command predicate and local writeback pipeline.
They describe the older routed checkpoint and cannot establish the corrected
candidate's critical endpoints. The corrected fresh implementation began after
the diagnostic exited, with no second concurrent Vivado run.

At 19:19 the corrected full-board synthesis reproduced WNS −0.477 ns / TNS
−75.894 ns with 312 synthesis setup-failing endpoints. At 20:45 the actual
placement checkpoint was generated; reported placement estimate WNS −1.053 ns.
The installed Vivado read back `Explore` for the subsequent physical
optimization. Both actual opt and placed DCP hashes are retained. The stage
estimates are diagnostic only; the current route and final timing gate are
still pending.
