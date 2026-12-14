# Independent Python/NumPy Golden Oracle for NMAForge CCL UVM v1.8.1
from .int8_oracle import int8_vdot, int8_gemm, quantize_int32
from .fp_oracle import fp16_to_float, bf16_to_float, float_to_fp32_bits, fp_dot_fp32
