# NMAForge V1.7.2 product baseline

Status date: 2026-12-09. This page is the single index for the **current**
product configuration and its verification and implementation status. Other
documents link here instead of repeating these values. Reports dated before this
baseline are historical: their numbers describe the RTL they were measured on.

If this page disagrees with the RTL, the RTL is authoritative and this page must
be corrected.

## 1. Source

| Item | Value |
|---|---|
| Branch | `nmaforge-v1.7.2-400mhz` (V1.7.1 on `main` plus the 400 MHz timing work, the compute cluster fixes and the stand-alone compute cluster UVM) |
| Last commit that changed product RTL | `ab25e730` (2026-12-09): compute cluster fixes CCL-BUG-F1…F7, see the [bug register](verification/A10_BUG_REGISTER.md) |
| 400 MHz netlist | r11, RTL `8d315f3c` (= `ab25e730` without the cluster fixes); r13 resynthesizes `ab25e730` |
| V1.7 baseline commit | `ac761b9a0caed09228edb990b95c253cb12d8066` (2026-12-04); rows marked V1.7 or V1.7.1 were recorded there or on `main` and not rerun on V1.7.2 |
| Version register | `VERSION = 0x1000000a` (A10) |
| ABI | v7.4, `ABI_INFO = {16, 64, 4, 7}`: 16-byte completions, 64-byte descriptors, minor 4, major 7 |
| Contract | [SPEC.md](spec/SPEC.md) · [SPEC_ZH.md](spec/SPEC_ZH.md) |

Every result below names the RTL it was measured on.
Uncommitted working-tree changes are not part of the baseline. When product RTL
changes, update the commit and rerun the evidence before carrying a status
forward.

### RTL filelist

[`dv/spyglass/a8_rtl.f`](../dv/spyglass/a8_rtl.f) is the plain RTL-only list. These
lists contain the same 59 RTL files and must stay synchronized:

| List | Used by |
|---|---|
| [`dv/spyglass/a8_rtl.f`](../dv/spyglass/a8_rtl.f) | SpyGlass; starting point for synthesis |
| [`dv/subsystem/top_smoke/sim/ai_accel.f`](../dv/subsystem/top_smoke/sim/ai_accel.f) | Top smoke (plus testbench files) |
| [`dv/uvm/sim/ai_accel_uvm.f`](../dv/uvm/sim/ai_accel_uvm.f) | Top-level UVM (plus testbench files) |
| [`fpga/xczu15eg/ai_accel_rtl.tcl`](../fpga/xczu15eg/ai_accel_rtl.tcl) | XCZU15EG FPGA flow |
| [`fpga/xilinx_a7_100t/ai_accel_rtl.tcl`](../fpga/xilinx_a7_100t/ai_accel_rtl.tcl) | Artix-7 FPGA flow |

The lists include the experimental dual-clock files, which the product top does
not instantiate. `rtl/research/` is in none of them.

## 2. Top module

| Top | Role |
|---|---|
| [`ai_accel_top`](../rtl/top/ai_accel_top.v) | **Product top.** Single clock. All product claims refer to it. |
| `ai_accel_dual_clock_command_path`, `ai_accel_dual_clock_shell` | Experimental. Separate control and compute clocks; not part of the product. |
| `ai_accel_top` with `NMAFORGE_ENABLE_MEMORY_FABRIC` | Experimental alternative SPAD wiring; off by default. |
| `asic/power/upf/ai_accel_top_experimental.upf` | Experimental power intent; not used by the product build. |

## 3. Product parameters

| Property | Product default | Where it is set |
|---|---|---|
| Scratchpad | **512 KiB**: 4 banks × 128 KiB (32768 × 32-bit words each) | `SPAD_WORDS_PER_BANK = 32768` on `ai_accel_top`; four banks are fixed |
| Matrix array | **16×16 INT8** physical array | `ARRAY_SIZE = 16`, default of `ai_tensor_matrix_core`; not exposed at the top |
| Matrix data layout | **4×4 tile-major** operands and results in SPAD | ABI; independent of the physical array size |
| Matrix banked reads | Up to 8 outstanding | `MAX_OUTSTANDING_READS = 8`, core default |
| CNM | **Enabled** | `ENABLE_CNM = 1` |
| AXI4 master | 128-bit data, 64-bit address, 4-bit ID, up to 4 outstanding reads | `M_AXI_ADDR_WIDTH = 64`; data width is fixed |
| DMA burst | 16 beats | `DMA_MAX_BURST_BEATS = 16` |
| AXI4-Lite slave | 32-bit data | Fixed |
| Host SPAD window | `0x10000`–`0x8ffff`; `SPAD_INFO = 0x00080000` bytes | Follows the SPAD size |
| Capabilities | `CAP = 0x001fff17`, `CAP2 = 0xfff` | `CAP2` reads `0x7ff` when CNM is disabled |

The 4×4 tile-major layout is how software packs tensors. The 16×16 array is how
many INT8 MACs the hardware has. A document that mentions 4×4 tiles is not
describing a 4×4 array.

### Parameterized alternatives

These are legal configurations, but **not** the product default:

| Alternative | Setting | Note |
|---|---|---|
| 256 KiB or 128 KiB SPAD | `SPAD_WORDS_PER_BANK = 16384` or `8192` | Host window and `SPAD_INFO` shrink with it |
| No CNM | `ENABLE_CNM = 0` | CNM opcodes are unsupported. Proposed as a PPA option in the [pre-synthesis decision record](verification/PRE_SYNTHESIS_DECISIONS.md) |
| 32- or 64-beat DMA bursts | `DMA_MAX_BURST_BEATS` | Performance experiment |
| 4×4 or 8×8 array | `ARRAY_SIZE` on the Matrix core | Block-level experiments only |

### Places that do not use the product default

Check these before quoting a result or building software:

| Location | Value used |
|---|---|
| Top smoke (`dv/subsystem/top_smoke/sim`) | 128 KiB; add `AI_SPAD_WORDS_PER_BANK=32768` for the product size |
| SpyGlass project | 256 words per bank, for analysis only |
| XCZU15EG build scripts | 8192 words per bank (128 KiB) |
| Artix-7 smoke top | 4096 words per bank (64 KiB) |
| `CIMFORGE_SPAD_BYTES_DEFAULT` in `sw/include/cimforge_regs.h` | 128 KiB; software should read `SPAD_INFO` instead |
| `ai_scratchpad`, `ai_accel_spad_subsystem`, `ai_accel_memory_fabric` module defaults | 8192 words per bank; the product top overrides them |

## 4. Simulation defines

| Define | Product synthesis | Effect |
|---|---|---|
| `VCS` | **Not defined** | Selects the behavioural scratchpad RAM, which also models per-word parity. VCS and SpyGlass runs define it. Without it the RTL instantiates Xilinx XPM memory. |
| `AI_SPAD_WORDS_PER_BANK` | Not used by RTL | Sets the testbench geometry and the DUT parameter in simulation |
| `NMAFORGE_ENABLE_MEMORY_FABRIC` | Not defined | Experimental SPAD wiring |
| `AI_SFU_LEGACY_ONLY` | Not defined | Removes the SFU stream fast path for comparison runs |

## 5. SRAM contract

Any ASIC memory wrapper must preserve the behaviour of
[`ai_scratchpad`](../rtl/memory/ai_scratchpad.v):

| Property | Requirement |
|---|---|
| Organization | 4 banks × 32768 × 32 bits, word-interleaved |
| Port A | Host/debug: 32-bit, byte write strobes |
| Port B | Scheduler: 32-bit scalar, 128-bit line with 16-bit write strobe, four-lane banked row, and four independent CNM row addresses |
| Read timing | Registered, two cycles from accept to data |
| Port conflict | A host access that coincides with a scheduler access is rejected with a host error, so at most one port uses a bank in a cycle |
| Initial contents | Undefined. The arrays have no reset; software must write before reading |
| Parity | Per-word parity exists only in the behavioural branch. The XPM branch ties parity errors to 0 |

**There is no ASIC SRAM branch in this repository.** The historical synthesis
used a private overlay of 32 single-port 4K×32 macros. That adapter predates the
current parity and protection contract and cannot be reused unchanged.

## 6. Clock and reset contract

| Item | Contract |
|---|---|
| Clock | One functional clock, `aclk`. All AXI, DMA, SPAD and compute logic uses it |
| Reset | `aresetn`, active low, asserted asynchronously |
| Release | The integrator must release `aresetn` synchronously to `aclk`, or meet recovery/removal timing. The top has no internal reset synchronizer |
| Traffic | No functional transaction until state has been re-initialized after release |
| Static-analysis constraints | [`a8_constraints.sgdc`](../dv/spyglass/a8_constraints.sgdc): one clock, one reset |
| Timing target | 400 MHz (2.5 ns) on V1.7.2; 250 MHz (4.0 ns) on V1.7.1 (`main`). Both meet setup pre-layout at five corners in the ASIC configuration (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`); SDC in [`asic/syn/sdc/`](../asic/syn/sdc/). Not post-layout or sign-off; see section 9 |

## 7. DV status

V1.7.2 (2026-12-09, VCS V-2023.12-SP1, Makefile-default SPAD size), on the RTL
of `ab25e730`: `ai_smoke`, `ai_run AI_RANDOM_CASES=20 AI_SEED=12345`,
`ai_cnm_signoff`; SFU (`random-latency`, `stream-equiv`, `act-modes`), CNN/KV
and Matrix (`datapath-random`, `core-random`) block regressions; the
stand-alone compute cluster UVM (row below). On `d6360d59` (same control RTL,
before the compute fixes): control UVM, descriptor-validator regression and the
parallel-compute UVM. Not rerun on V1.7.2: top-level UVM
(`uvm_p2_dut_cov_regress`, `uvm_xprop`), DMA UVM, FP suite.

| Suite | SPAD | Result |
|---|---|---|
| Stand-alone compute cluster UVM, `make -C dv/subsystem/compute_cluster/sim regress` (V1.7.2) | BFM | 112/112 runs pass (98 default build, 14 build-option runs); functional covergroups 4/4 at 100%; DUT line/cond/toggle/FSM/branch 90.47/86.29/84.68/87.62/89.69%. [Test plan](../dv/subsystem/compute_cluster/docs/TESTPLAN_ZH.md) |

Tool: VCS V-2023.12-SP1_Full64, 2026-12-04 (V1.7). All results are pre-layout RTL
simulation. The top-level UVM, 512 KiB smoke, 512 KiB seeded and DMA rows were
run on a clean export of the source commit.

| Suite | SPAD | Result |
|---|---|---|
| Top-level UVM, `uvm_p2_dut_cov_regress` | 512 KiB | 24/24 runs pass; UVM warning/error/fatal 0/0/0 |
| Top-level UVM with X-propagation, `uvm_xprop` | 512 KiB | Pass |
| Top smoke, `make ai_smoke AI_SPAD_WORDS_PER_BANK=32768` | 512 KiB | `TEST PASS`, 840.32 µs |
| Seeded top regression, `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345 AI_SPAD_WORDS_PER_BANK=32768` | 512 KiB | `TEST PASS`, 984.72 µs |
| Top smoke and seeded regression at their Makefile defaults | 128 KiB | Pass |
| Control block UVM | n/a | 9/9 tests pass |
| DMA block UVM | n/a | 19/19 tests pass, plus the 12-case store-side `output_gate1` scoreboard |
| `ai_cnm_signoff` and SPAD-arbiter test | Block level | Pass. `signoff` is the Makefile target name, not a sign-off claim |
| Command-processor, Matrix, SFU and CNN/KV block suites | n/a | Pass, recorded in the [update log](project_update_log.md) |
| FP block suite (`run`, `dot-core-*`, `dot-uvm-regress`) | n/a | Pass on V1.7.1, 2026-12-06; UVM 220/220 bit-exact on each of two seeds |
| Real compute-cluster UVM (top-level), `uvm_compute_cluster_regress` | 512 KiB | **Fails its coverage gate** on V1.7 and V1.7.1 (not rerun on V1.7.2): applicable compute coverage 80 %, `matrix_banked_fault_cancel` and `cplq_full` never hit. All functional checks before the gate pass. Open |

V1.7.1 rerun (2026-12-06, VCS V-2023.12-SP1, Makefile-default SPAD size):
top-level UVM `uvm_p2_dut_cov_regress` and `uvm_xprop`, `ai_smoke`, the seeded
regression, `ai_precheck`, `ai_cnm_signoff`, `ai_no_cnm_check`, control UVM
(9/9), DMA UVM (19/19), the FP suite and `asic/syn/tb/run_spad_checks.sh` all
pass. The compute-cluster row above is the only failing gate, and it fails on
the V1.7 baseline as well.

Opcode support in the top-level UVM platform is 30/30: 27 opcodes have a golden
or DMA predictor and the three macro opcodes have a child-sequence check. This
means each opcode *can* be checked. It is not a statement about operand, fault
or interleaving coverage.

### Coverage: not closed

Merged results of the 24-run regression:

| Metric | Result |
|---|---:|
| Functional groups hit | 25/25 |
| Functional groups at 100% | 17/25 |
| Functional group score | 94.02% |
| DUT line | 78.36% |
| DUT condition | 69.89% |
| DUT toggle | 68.88% |
| DUT FSM | 37.54% |
| DUT branch | 73.42% |

The regression target does not enforce a percentage. Groups below 100% include
reset phase (59.52%), P1 fault recovery (74.83%), reset (75%), fault (75%) and
compute cluster (80%). The three Matrix FSM exclusions in
`dv/uvm/sim/dut_cov_waivers.el` rely on pre-V1.7 proofs.

Details: [UVM platform](../dv/uvm/README.md) ·
[verification plan](verification/VPLAN.md) ·
[verification matrix](../dv/VERIFICATION_MATRIX.md) ·
[requirement traceability](verification/A10_DV_RTM.md)

### VC Formal: not rerun on V1.7

The last results are from VC Formal V-2023.12-SP2 on earlier RTL:

| Block | Last result | RTL changed since? |
|---|---|---|
| Parallel dispatcher | 14 properties proven; the last 3 of the expanded set unverified because no license was available | Yes |
| Command-processor completion ownership | 9 proven; the reset-epoch property unverified | Yes |
| SPAD arbiter | 14/14 proven, 13 non-vacuous | Yes |
| Matrix FSM guards | 5/5 proven | Yes |
| BF16/FP16 dot core | 12/12 canonical properties proven; full-domain progress bound inconclusive | No |
| Experimental dual-clock FIFO | 12/12 proven, 6/6 covers | No (not in the product top) |

There is no project-wide formal sign-off.

## 8. Static-analysis status

Tool: SpyGlass V-2023.12-SP1, GuideWare `block/rtl_handoff`, rerun on 2026-12-04
on a clean export of the source commit. The project uses the behavioural RAM at
256 words per bank, so this is structural RTL evidence, not sign-off of the
full-size memory or a netlist.

| Goal | Fatal | Error | Warning | Info | Note |
|---|---:|---:|---:|---:|---|
| Lint `lint_rtl` | 0 | 0 | 0 | 3 | Rerun on V1.7.1 on 2026-12-06; 40 warnings waived in `a8_lint_waivers.swl`; `run_spyglass_a8.sh lint` passes its baseline gate |
| CDC `cdc_setup` | 0 | 0 | 0 | 9 | 2026-12-04 |
| CDC `cdc_verify_struct` | 0 | 0 | 0 | 55 | One clock domain, 2026-12-04 |
| RDC `rdc_verify_struct` | 0 | 0 | 0 | 49 | One reset domain; `report_all_reset_cross no`, 2026-12-04 |

The former open lint item (`AsyncResetOtherUse` on `source_word_r` in the KV
engine) was closed by resetting the register in `59144409`.

The experimental dual-clock path was last analyzed on 2026-11-30 and has not
been rerun on V1.7.

Details: [static-analysis report](verification/STATIC_ANALYSIS_REPORT.md) ·
[RDC status](verification/RDC_STATUS_ZH.md) ·
[dual-clock CDC disposition](verification/CDC_DUAL_CLOCK_DISPOSITION_ZH.md)

## 9. ASIC implementation status

| Step | V1.7.2 (400 MHz) | V1.7.1 (250 MHz, `main`) |
|---|---|---|
| Logic synthesis | DC V-2023.12-SP1, full top, ASIC configuration, TSMC28 HPC+ 7T SVT+LVT, 32-beat DMA burst; DC at 2.2 ns (over-constrained). Accepted netlist r13 (RTL `ab25e730`, tree 2074ccb6); it predates the Matrix fixes CCL-BUG-F8/F9/F10 | DC at 3.6 ns, SVT |
| PrimeTime STA | PT V-2023.12-SP2 at 2.5 ns, five corners: setup WNS +0.0002 (ssg −40 °C) to +0.638 ns, so 400 MHz meets setup without derate. With a flat ×1.1 delay derate: ssg −40 °C −0.236 ns, ssg 125 °C −0.094 ns, i.e. about 365 MHz (estimated from slack). Area 1,766,580 µm², vectorless power 110.9 mW | PT at 4.0 ns: setup WNS +0.280 to +1.179 ns |
| Hold, reset removal | Negative with an ideal clock at every corner (expected before CTS) | Same |
| LEC, DFT, gate-level simulation | Not run | Not run |
| SAIF-based power | Not run | Not run |
| Place and route, sign-off DRC/LVS | Not run | Not run |

Per-run tables (r9–r13, including the rejected r12) are in the
[synthesis report](verification/TSMC28_SYNTHESIS_REPORT.md); commands are in the
[update log](project_update_log.md). The flow is [`asic/`](../asic/README.md); libraries, SRAM macros and the
private environment file stay outside the repository. The ASIC build replaces
the behavioural scratchpad and SFU operand caches with SRAM wrappers;
`asic/syn/tb/run_spad_checks.sh` compares the wrapper with the reference RTL.

Still needed before sign-off: floorplan, clock-tree synthesis and hold fixing,
a reset tree for `aresetn` removal, post-route STA with parasitics, LEC, DFT and
SAIF-based power.

Historical data, **not** V1.7.x PPA: the earlier
[TSMC 28 nm study](verification/TSMC28_SYNTHESIS_REPORT.md) (TT only, source
commit unknown) and the block-level runs in the
[performance and PPA report](architecture/PERFORMANCE_PPA_REPORT_ZH.md).

## 10. Maintaining this page

- Change a parameter here only after it changes in `ai_accel_top`.
- A new result needs its commit, command, tool version and SPAD size.
- Do not copy these tables into other documents; link to them.
- Dated reports and raw evidence stay as they were recorded. Add a note when one
  is superseded.
