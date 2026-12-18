# V1.11 RTL bug tracker

Date: 2026-12-18. Branch: `nmaforge_v1.11_fpga_prototyping_software_validation`.
Starting revision: `1ebce5e4bbdf71f2c36c2c5be05647033f19762e`.
The frozen V1.10 branch points to `d6e96311bf56654b6bb04fa3c3262530e217cefd`.

Evidence is real VCS V-2023.12-SP1, UVM 1.2, DPI-C on the 512 KiB,
CNM=0, B-cache=0, 32-beat ASIC configuration. Raw artifacts are retained
locally below `runs/v111_phase8_phase9_20261218/` (ignored by Git).

| Bug | Failing stimulus (seed) | Pre-fix evidence | Root cause / correction | Post-fix result |
|---|---|---|---|---|
| P8-01 external CMDQ / DMA AR | `phase8:0:80000`, live append during first payload address stall | `p8_arb_pre/phase8_case0/run.log`, 5,875 ns, AR stability and fatal | Descriptor busy directly selected the shared AR mux. Latch the selected source while a valid address is stalled; release at handshake. Count DMA AR at its actual ready/valid handshake. | PASS; 397 cycles with DMA AR stalled and descriptor AR requested (`p8_cover`). |
| P8-02 DMA ABORT | `phase8:1:80001`, `phase8:2:80002` | `p8_pre/phase8_case1/run.log` at 5,035 ns; `phase8_case2/run.log` at 5,385 ns; AR/AW stability fatals | Abort withdrew published VALID before READY. Preserve published AR, register its tag if admitted during abort drain, consume RLAST. Preserve published AW, latch abort, finish W and drain B. An unpublished address may be cancelled. | Both PASS, one observed abort/stall cycle per channel; case 9 independently observes abort with a read outstanding, then recovery. |
| P8-03 DMA length round-up | `phase8:3:80003`, `phase8:4:80004`, `phase8:5:80005` | `p8_pre/phase8_case{3,4,5}/run.log`: coverage illegal AxLEN=255 for 65533–65535 words | 16-bit addition of 3 wrapped before dividing by 4. Widen the addition to 17 bits. | PASS for all three lengths, full seeded load/store readback into a distinct DDR window, independent DMA checks. |

The first arbitration attempt in `p8_pre/phase8_case0` passed; its three
descriptors had no forced live-append collision. The revised reproducer
adds a 500-cycle initial payload stall and a later descriptor submission.
This failed with the original RTL before the router fix. The other initial
failures were captured before modifying RTL.

DV compatibility findings:
- CNM=0 elaboration initially had unconditional references to the absent
  generate block. Parameterized bind retains other observations/assertions.
  The first CNM=0 execution exposed a scoreboard error for the no-busy
  ERR_OP stub; the checker now requires a preceding CNM launch and the
  error/done response. The C checker verifies ERR_OP and recovery.
- The 16-beat coverage illegal bin incorrectly treated legal 32-beat ASIC
  bursts as failures. The address monitor checks against the elaborated
  configured burst maximum and retains an illegal bin above 32 beats.
- CPLQ Full was observable by CSR but its UVM observation was undriven.
  The bind now samples the actual full condition and the monitor feeds the
  coverage subscriber. Coverage additionally samples real DMA activity,
  ring depth, abort and AXI stalls.
- No V1.10 reference/netlist was updated; no V2.0 RTL architecture entered.

Scope of evidence: protocol checks, C data readback, independent UVM
scoreboards and coverage. Timing, LEC, physical implementation and board
measurements are separate gates. The old RTL failure logs and VDBs are in
`p8_pre` and `p8_arb_pre`; intermediate `p8_post` exposed the burst-bin
and empty compute-memory-observation issues; `p8_post2` is the first 7/7
focused passing run. The later coverage-focused run is `p8_cover`.

The final 1,000-case strict regression (`p8_randomclosure`) adds 90
randomized arbitration/live-append cases, 90 randomized AR/AW abort
cases and nine seeded maximum-length cases, all passing. The same
protocol coverpoints recorded 35,418 arbitration cycles, 46 AR abort
cycles and 46 AW abort cycles across directed and random cases.
