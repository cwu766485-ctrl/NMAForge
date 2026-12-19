# V1.11 Phase 12 FPGA deployment readiness

Date 2026-12-19. Baseline Phase 10/11 commit `b129f91f48e77e783702dbd08f9386e7bdacb84e`, pushed to the V1.11 branch. V1.10 remains frozen at `d6e96311bf56654b6bb04fa3c3262530e217cefd`. This phase keeps the single-clock architecture, existing models and M0–M4 Runtime. M0 is the bring-up path, M3 the preferred measured RTL mode, M4 an experimental reference.

## 12.0 Source, profiles and tools

| Profile | SPAD | CNM | B cache | DMA burst | Nominal PL | ILA |
|---|---:|---:|---:|---:|---:|---:|
| `zu15eg_bringup` | 512 KiB | 0 | 0 | 32 | 100 MHz | ON |
| `zu15eg_bringup_128k` | 128 KiB | 0 | 0 | 32 | 100 MHz | ON |
| `fpga_optimized` | 128 KiB | 1 | 1 | 16 | 100 MHz | ON |

`config/profiles` contains the shared profile data. `spad_config.tcl` reads it for Vivado, BSP and legacy JTAG. A conflicting geometry override fails. The device is fixed to `xczu15eg-ffvb1156-2-i`, MMIO to `0xA0000000`, hardware version `0x1000000A`. A 150/200 MHz or ILA-off experiment requires an explicit configuration, a separate build directory and its own evidence. The AXI module metadata now advertises the actual maximum supported 32-beat burst.

The first board attempt correctly stopped at missing `NMAFORGE_VENDOR_XPR`. Further local search found the board-owner reference in an existing private ZU15EG demo, with a Vivado 2022.1 XPR for the exact target part and a matching SHA256 of the board schematic in the earlier NMAForge board material. Only a private working copy of the XPR and its source directory was opened in Vivado 2026.1. PS DDR/MIO settings are cloned from the reference; no guessed PS settings are used and no vendor collateral is included in the public source or preparation archive.

Actual tool discovery/launch: Vivado 2026.1 with usable synthesis license; Vitis Unified 2026.1 with GCC 13.4.0; XSDB Tcl 2026.1 returns version successfully; Vitis 2026.1 XSCT reports disabled. Legacy Vitis 2024.1 XSCT is also installed and starts. Unified 2026.1 build required a fixed local server port and UTF-8 Windows command environment after the initial localized-output decoding failure. `build_rc_vitis.py` is the matched current tool path. `build_rc_apps.tcl` retains a compatible HSI path for installations with XSCT.

### Existing script audit

| Existing entry points | Phase 12 disposition |
|---|---|
| `spad_config.tcl`, `run_board_build.ps1/.sh`, `build_board.tcl` | Central profile defaults, separate output, reference part check, actual XSA connectivity validation, export gate. |
| `synth_ai_accel_ip.tcl`, `implement_ai_accel_ip.tcl`, `run_vivado_synth.ps1`, `run_vivado_impl.ps1` | One canonical OOC build; removed redundant implementation invocation and corrected checkpoint directory; added methodology report. |
| `synth_freq_sweep.tcl`, `run_freq_sweep.ps1/.sh` | Shared profile, explicit sweep frequency. |
| `finalize_board_build.tcl` | Diagnostic export recovery for an existing run. RC acceptance requires fresh matching build summary, timing and source evidence. |
| `generate_baremetal.tcl`, `build_baremetal.ps1`, `generate_v111_app.tcl`, `build_v111_baremetal.ps1/.sh` | Historical HSI paths. Unified profile replaces divergent clocks, fresh outputs and checked exit code. Phase 12 uses independent stages in the new builder. |
| `jtag_run_baremetal.tcl`, `run_baremetal.ps1`, `run_v111_baremetal.ps1/.sh` | Historical JTAG/UART entries; PSU_INIT and BIT can be loaded directly from export. RC uses manifest, fresh nonce, matched artifact checks and per-stage report. |
| `jtag_validate.tcl`, `run_jtag_validate.ps1` | Historical DAP test requires an explicitly reserved diagnostic DDR base. RC DDR test only uses linker-owned memory. |
| `verify_ila.tcl`, `run_verify_ila.ps1` | Physical LTX/debug-core validation requires board connection; current candidate uses System ILA mixed mode. |

## 12.1 Hardware implementation

Actual pre-implementation XSA from the corrected board Block Design was inspected by `inspect_xsa.py`. It records nominal 100 MHz with an actual configured clock of 99,999,001 Hz, ASIC functional parameters as requested, AXI4-Lite 32-bit control through HPM0, 128-bit AXI4 DMA with a 64-bit core address bus and a 49-bit PS HP0 address interface through SmartConnect, 32-beat maximum burst metadata, 1 MiB MMIO aperture, PL IRQ0 and PS single-clock/reset connectivity. The `proc_sys_reset` IP reports propagated `C_EXT_RESET_HIGH=0`. System ILA mixed mode connects both AXI interfaces and two native IRQ/reset probes. The earlier two board attempts exposed an ILA probe-width propagation issue; one also attempted to set the read-only propagated reset polarity. Both were corrected before the current complete board build. These attempts are preserved in local evidence.

## 12.2 A53 build and addresses

The real Vitis Unified BSP and FSBL build from the corrected pre-implementation XSA succeeded. All eight independent ELF builds passed after adapting the linker to the actual low DDR region and SDT timer headers. The build extracts the accelerator SPI ID 121 from the actual generated SDT, with level-high trigger, and uses the actual BSP timestamp clock 33,333,000 Hz. Polling stages compile independently of IRQ initialization. Linker maps, AArch64 ELF headers, load segments, symbols, cache hooks, heap and stack symbols were inspected. The preferred OCM PS-only hello was attempted using the largest aligned gap outside actual FSBL PT_LOAD ranges; the link overflowed by 26,624 bytes, so the hello uses the reserved low DDR application region.

Actual XSA-generated application DDR window is `[0x00100000, 0x7ff00000)`. The high DDR window in the generated BSP is excluded from the application link region. The full demo contains the DMA workspace and DDR-test buffer as separate 64-byte-aligned static objects; actual linker ranges are in the test report. DMA addresses are validated against the workspace, 64-bit overflow is rejected, and real DMA buffers stay below 4 GiB. FSBL occupies OCM. IRQ is a separate stage. The initial cross-object-only build and actual BSP/ELF build are distinct evidence domains.

## 12.3–12.6 Debug, models and deployment automation

- `deployment/prepare_models.sh` runs the independent CPU reference and produces fixed INT8 weights, inputs, four full layer checkpoints, outputs, CRC32 and SHA256. Seed 20261218 matches Phase 10; the actual Host Mock fixture check passed both models with M0/M3/M4 on 512 KiB and 128 KiB. Model code checks each layer, logits, useful MAC count and zero CPU GEMM fallback.
- `deployment/deploy.ps1` and `deploy.sh` call the same controller. Preflight checks manifest and SHA256SUMS, profile and actual XSA; DryRun reports the planned stages without hardware. Actual modes use JTAG-only loading, unique fresh UART/JTAG logs and per-stage nonce, result symbol and return checks. Matching PSU_INIT is read from the portable package.
- The debug guide documents System ILA trigger scenarios and the configurable synthesized-net internal ILA hook. Board implementation reports are the source of resource/timing impact. Physical capture and debug-core verification require the board.
- Offline tests exercise missing/mismatched files and payload, profile/geometry/frequency, UART timeout, stale or duplicated log, JTAG failure, incomplete model, Golden mismatch and benchmark parsing through synthetic text fixtures. Linux and Windows tests have separate evidence.

## Evidence domains and remaining gates

See [deployment test report](V1_11_DEPLOYMENT_TEST_REPORT.md), [bring-up checklist](V1_11_BOARD_BRINGUP_CHECKLIST.md), [debug guide](V1_11_FPGA_DEBUG_GUIDE.md) and [build manifest](V1_11_BUILD_MANIFEST.json). All reported timing is configured or simulated until physical board measurement. Mode comparisons from Phase 11 remain RTL simulation metrics. OOC, full board implementation and real XSA-matched BSP/ELF builds have their own gates. The RC package gate requires actual nonnegative routed setup/hold, DRC and matched bitstream/XSA/FSBL/ELF artifacts.

## 100 MHz implementation status (2026-12-19 16:29 CST)

Current actual OOC and full-board routed timing both FAIL the setup gate. OOC WNS/TNS are -3.631 ns/-92,941.594 ns; full board WNS/TNS are -2.602 ns/-64,179.184 ns. Board bitstream generation passed with zero DRC errors, and routed no-clock/unconstrained internal endpoints are zero. The actual BIT is held as diagnostic evidence. The parent exported the matched BIT/XSA/LTX/PSU_INIT at 16:50. The final XSA standalone BSP, FSBL and all eight actual AArch64 ELF builds passed at 18:14. The diagnostic distribution includes those artifacts under `nondeployable/` and retains the failed timing gate. The negative setup margin blocks RC deployability even if the artifact export and A53 build succeed. The 150/200 MHz runs are NOT RUN. The actual board remains BOARD REQUIRED. See the deployment test report for recorded metrics and bounded background monitoring.

## DSP mapping optimization experiment

Vivado 2026.1 4×4 MAC array OOC synthesis reproduced the existing implementation with 0 DSP48E2 and 2,386 CLB LUTs. Binding the existing `use_dsp` attribute to each signed 16-bit product wire uses all 16 DSP48E2 and 1,204 CLB LUTs (-49.5%), with 1,041 registers versus 1,281 baseline. Arithmetic, bit widths, clocks, reset behavior and latency are identical. VCS array regression for sizes 8/16, seeds 20261218/20261219 (4/4), and top smoke with 512 KiB, 20 random cases, seed 20261218 PASS. The full 16×16 isolated mapping audit also passed, using the same array parameters and 10 ns target in separate runs:

| Array | Baseline DSP | Candidate DSP | Baseline CLB LUT | Candidate CLB LUT | Baseline FF | Candidate FF |
|---|---:|---:|---:|---:|---:|---:|
| 4×4 | 0 | 16 | 2386 | 1204 | 1281 | 1041 |
| 16×16 | 0 | 256 | 31821 | 15982 | 18945 | 14850 |

The 16×16 CLB LUT reduction is 49.8%, and FF reduction is 21.6%. These standalone OOC reports have unconstrained array input/output ports; they cannot establish full-system Fmax. The first 16×16 Vivado attempt failed with a tool exception while sharing the board-build work directory, and an isolated-directory retry successfully completed both variants. A fresh 512 KiB, System ILA-on, 100 MHz board implementation with Performance_Explore and explicit 8-thread budget is in progress in its own output directory. Final routed timing is required before claiming 100 MHz closure or selecting higher frequencies.

The optimized product accelerator OOC IP synthesis in the actual board build completed with zero errors and zero critical warnings at 18:39. Product resources changed from 174,833 to 157,725 CLB LUTs (-9.8%), 69,377 to 65,276 FFs (-5.9%), and 121 to 377 DSPs (+256), with 131 BRAM tiles in both variants. These are directly comparable product IP synthesis reports at 512 KiB, 32-beat burst, CNM/B cache disabled. Board implementation remains in progress.

An independent candidate registers two command-invariant GEMV tensor extents at launch, leaving command cycles and arithmetic widths unchanged. VCS Matrix Core random plus product GEMV checks (seed 20261218) passed. Actual isolated Matrix Core OOC synthesis at 100 MHz, GEMM B cache disabled, compared baseline setup WNS +1.019 ns with candidate +0.940 ns. The candidate did not improve the standalone worst estimated timing and is not integrated into the product source. The experiment and its patch remain in local evidence; full-system critical paths must be re-evaluated after the current DSP-mapped board route.

### Shared Matrix overlap epilogue

The existing overlap capture performs `post_process_matrix` on 256 output words in one cycle, although the SPAD line port consumes four words per accepted cycle. The candidate snapshots raw accumulators and command shift/activation, then performs the identical epilogue on four words at the line interface. No extra clock, pipeline stage, descriptor/ABI change, array resizing, or intended cycle change is introduced. Actual 16×16 Matrix Core OOC synthesis (100 MHz, GEMM B cache disabled) reduced CLB LUTs from 110,155 to 52,106 (-52.7%), with FFs increasing from 40,721 to 42,842 and DSPs unchanged at 269. Estimated setup WNS changed from +1.019 to +0.501 ns. This is a resource/physical mapping optimization, and the actual full board route must establish its timing result.

Actual VCS Matrix Core randomized and directed gates passed; all 18 reported case cycle counts exactly matched the unmodified baseline at seed 20261218. Top smoke (512 KiB, 20 random, same seed) passed. Both full-size TinyGPT2 and TinyViT passed VCS/DPI-C/UVM Phase 9 layer and final Golden checks at seeds 20261218 and 20261219 (4/4). M3 and M4 guarded full-model Phase 10 checks with seed 20261218 also passed 4/4. The V1.10 frozen ASIC source and netlist are preserved. V1.11 ASIC timing would require a new actual synthesis/STA review if this local change is adopted for ASIC.

The DSP-only `Performance_Explore` board build completed placement at 19:27, with estimated post-placement WNS -2.395 ns. At 20:12:54, a bounded watchdog stopped its post-placement physical optimization after 45 minutes of diminishing timing gains (last estimated WNS -2.124 ns). The genuine placed checkpoint is retained, SHA256 `399CB247DD500093A49738CE8916777FA64465676B5D89096E47FAA6F1A6A861`. DSP-only detailed routing is NOT RUN. This is a deliberate experiment time limit and no deployable result. A separate native Windows one-shot queue was started at 19:51 for the DSP+shared-epilogue source, with five-minute checks, a 3-hour maximum prior-build wait and a 4-hour maximum per implementation. It runs 512 KiB, 100 MHz, System ILA enabled, default implementation strategy and eight-thread budget. Higher 150/200 MHz runs are contingent on routed nonnegative setup/hold, DRC and sufficient measured margin for the next clock. The queue stops on failed timing, tool exit, stagnation or its finite limit.

At 20:38 the actual DSP+shared-epilogue product IP synthesis completed with zero errors and zero critical warnings. 106,785 CLB LUTs, 67,333 FFs, 377 DSPs and 131 BRAM tiles were reported. Relative to the original 174,833 LUT product IP, LUT use fell by 38.9% (66,048 LUTs), from 51.23% of the XCZU15EG to 31.29%. Current optimized full-board implementation is running under the autonomous bounded queue; no clock frequency closure is inferred from synthesis.

The actual combined full-board synthesis report (20:45 CST) records 113,980 LUT, 76,919 FF, 203 BRAM, 377 DSP; baseline full board used 182,028 LUT, 78,963 FF, 203 BRAM, 121 DSP. Estimated WNS/TNS improved from -3.369/-41,465.578 ns to -2.984/-28,395.836 ns. The top estimated critical path has shifted to `mixed_precision_dot_core_u/u_acc/accumulator_bits_reg[23]` → `[25]`. The 100 MHz default-strategy route remains pending and the native queue will record terminal status.

### FP32 accumulator timing experiment (2026-12-19)

Following the combined board synthesis critical path in the mixed-precision FP32 accumulator, the combinational adder was optimized using bounded signed exponent widths, a staged sticky right shifter and binary leading-zero search. A second equivalent variant uses biased effective exponents, removing bias subtraction and addition from the datapath. Actual Vivado 2026.1 standalone accumulator OOC synthesis at 10 ns produced WNS -2.746 ns (original), -0.971 ns (bounded exponent), and -0.242 ns (biased exponent), improving the estimated path by 2.504 ns. The first biased synthesis attempt failed in the tool; an isolated retry completed with zero errors. Actual Formality V-2023.12-SP3 RTL-to-RTL verification of the biased variant against the original passed all 32 output compare points, with zero failed or aborted points and no unmatched points. Actual VCS one million input-pair comparisons, independent FP32 addition/accumulation tests and mixed-precision UVM 220/220 (seed 20261219, no warning/error/fatal) passed. No cycle or arithmetic interface change is introduced. Full integrated routed timing still requires a new build.

### Completed shared-epilogue 512 KiB route and next Matrix timing corrections

The actual combined full-board route completed at 22:38. Routed WNS -2.259 ns, TNS -48,984.605 ns, WHS +0.011 ns, THS 0 ns, no-clock and unconstrained internal endpoints zero. Bitstream generation completed with DRC 0 errors at 22:46. Actual routed DCP, BIT, timing, methodology, DRC, power and route status reports and their hashes are preserved. The negative-timing export cleanup was stopped at 22:48 due to actual low available host virtual memory (1,670,260 KiB), releasing memory for the next independent implementation; the matched XSA export for this failed build is NOT RUN. Setup closure remains FAIL.

The worst routed paths include Matrix response FIFO head to output write-column enable (two chained DSPs in GEMV response address verification), live M/N geometry to cache metadata, and output accumulator selection to SPAD BRAM. The next local RTL candidate retains full response context checking but exploits the 16-byte aligned, at-most-65536-byte B stride to compute the same modulo-32-bit address with a 19x13-bit product. Command-invariant 33-bit extent products are snapshotted at launch. A four-word aligned accumulator-line selection replaces four redundant word selections; the epilogue intermediate is 43 bits, sufficient for four signed 40-bit accumulators plus a signed 32-bit bias. External widths, rounding, saturation, cycle/clock interface and error checks remain unchanged. An initial sign-extension error in the experimental narrow epilogue produced a VCS failure and was corrected before integration. Actual Formality combinational address/epilogue equivalence passed 64/64 output bits against the baseline for all 42-bit signed accumulator inputs and all address fields; the 42-bit bound follows from the implemented four-way reduction. Actual VCS Matrix Core random/accumulation/fault and product GEMV, top smoke (512 KiB, seed 20261219), and real VCS/DPI-C/UVM Phase 9 and M3 full models at 128 KiB (4/4) passed.

Next independent board implementation uses the explicit 128 KiB backup profile (ASIC functional parameters, 100 MHz, ILA ON), FP32 and Matrix arithmetic corrections. It is queued behind the completed failed 512 KiB run, with its own source snapshot.
