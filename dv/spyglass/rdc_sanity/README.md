# RDC sanity projects

These three minimal projects exercise the V-2023.12-SP1 `rdc/rdc_verify_struct`
methodology without depending on the product hierarchy.

- `clean` uses one reset domain for both sequential endpoints.
- `unsafe` captures data from a flop reset by `reset_a_n` into a flop reset by
  `reset_b_n`.
- `corrected` uses the same reset domain for both endpoints.

Run from this directory with `./run_rdc_sanity.sh`. The script copies each
project into a temporary directory, records SpyGlass version, wall time, CPU
time, peak RSS, swap counters, child process state, exit status, and extracts
the `Ar_resetcross01` result. Generated SpyGlass databases stay outside the
repository.
