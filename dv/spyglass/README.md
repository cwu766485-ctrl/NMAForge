# NMAForge SpyGlass static verification

`a8_static.prj` analyzes active synthesizable RTL and excludes testbench/SVA
sources. The public profile uses the behavioural scratchpad with a structural
memory threshold; a foundry macro adapter belongs only in an ignored private
overlay.

From a Linux EDA environment with SpyGlass loaded:

```bash
cd <NMAForge>/dv/spyglass
chmod +x run_spyglass_a8.sh
./run_spyglass_a8.sh lint
./run_spyglass_a8.sh cdc
./run_spyglass_a8.sh rdc
```

Current results and limits are in the
[static-analysis report](../../docs/verification/STATIC_ANALYSIS_REPORT.md). The
project analyses 256 words per bank; the product default is 32768 (see the
[product baseline](../../docs/PRODUCT_BASELINE.md)).

The current architecture has one functional clock, `aclk`, and active-low
reset `aresetn`.  Expected CDC outcome is no unintentional clock crossing;
this is not a claim that future PS/DDR/accelerator multi-clock integration is
already covered.  RDC is intentionally not waived: an asynchronous reset
release reported by SpyGlass must be classified as either an integration
assumption (reset is synchronously released upstream) or corrected by an
explicit reset synchronizer.

Do not waive lint/CDC/RDC findings globally.  Record every accepted finding
with its rule, instance/path, rationale, owner and review date in a committed
waiver file.

The initial A8 run was made without the `Advanced_CDC` and `rdc_adv_checker`
license features. Later runs had them. If a report says that advanced rules were
not run, treat it as a tool-coverage limitation, not as an RTL pass or an RTL
violation, and record it explicitly.

`run_spyglass_a8.sh all` runs the lint, CDC and RDC goals but skips the lint
baseline check. Use the `lint` command for the gate.

The lint command compares the reported warning counts by rule and source file
against `lint_baseline.json` using `check_lint_baseline.py`; any increase,
missing/incomplete report, or reported Fatal/Error fails the gate. A baseline is
only a regression ceiling, not a waiver or evidence that individual findings
have been reviewed. After reviewing changes, update it with:

```bash
python3 check_lint_baseline.py \
  a8_static/ai_accel_top/lint/lint_rtl/spyglass_reports/moresimple.rpt \
  lint_baseline.json --write
```

`a8_static.prj` reads `a8_rtl.f`; the independent dual-clock project reads
`cdc_dual_clock_rtl.f`. Run its structural checks with
`./run_spyglass_a8.sh dual_cdc` and `./run_spyglass_a8.sh dual_rdc`. It is not
the shipping single-clock top.
