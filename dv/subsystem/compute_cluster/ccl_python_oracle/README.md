# ccl_python_oracle — Independent Python Golden Oracle

Independent reference implementation for NMAForge CCL UVM v1.8.1:

- `int8_oracle.py`: INT8 VDOT, INT8 Matrix GEMM, arithmetic right-shift rounding, ReLU/ReLU6, INT32 saturation.
- `fp_oracle.py`: IEEE-754 FP16/BF16 decode (including subnormals/Inf/NaN) and FP32 round-to-nearest-even dot-product accumulation.
- `cross_check.py`: Built-in boundary self-checks and optional JSON trace cross-validation against the SystemVerilog golden model.

```sh
python3 dv/subsystem/compute_cluster/ccl_python_oracle/cross_check.py
```
