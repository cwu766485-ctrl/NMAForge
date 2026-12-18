CC ?= gcc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Wshadow -Wconversion -Iinclude -Ihal/mock -Ihal/dpi -Ihal/xilinx
BUILD_DIR := build

DRIVER_SRCS := driver/nma_driver.c golden/nma_golden.c hal/mock/nma_hal_mock.c
RT_SRCS := \
	runtime/nma_layout.c \
	runtime/nma_spad_alloc.c \
	runtime/nma_runtime.c \
	operators/nma_ops_matrix.c \
	operators/nma_ops_fp.c \
	operators/nma_ops_cnn.c \
	operators/nma_ops_sfu.c \
	operators/nma_ops_kv.c \
	operators/nma_ops_transformer.c
XILINX_OBJ := $(BUILD_DIR)/nma_hal_xilinx.o

.PHONY: all test test_driver test_runtime clean

all: $(BUILD_DIR)/test_driver_mock $(BUILD_DIR)/test_runtime_operators $(BUILD_DIR)/example_basic_gemm $(XILINX_OBJ)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(XILINX_OBJ): hal/xilinx/nma_hal_xilinx.c include/nma_hal.h hal/xilinx/nma_hal_xilinx.h | $(BUILD_DIR)
	$(CC) $(CFLAGS) -DNMA_XILINX_HOST_STUB -c $< -o $@

$(BUILD_DIR)/test_driver_mock: tests/test_driver_mock.c $(DRIVER_SRCS) | $(BUILD_DIR)
	$(CC) $(CFLAGS) $^ -o $@

$(BUILD_DIR)/test_runtime_operators: tests/test_runtime_operators.c $(DRIVER_SRCS) $(RT_SRCS) | $(BUILD_DIR)
	$(CC) $(CFLAGS) $^ -o $@

$(BUILD_DIR)/example_basic_gemm: examples/example_basic_gemm.c $(DRIVER_SRCS) | $(BUILD_DIR)
	$(CC) $(CFLAGS) $^ -o $@

test_driver: $(BUILD_DIR)/test_driver_mock $(BUILD_DIR)/example_basic_gemm $(XILINX_OBJ)
	./$(BUILD_DIR)/test_driver_mock
	./$(BUILD_DIR)/example_basic_gemm

test_runtime: $(BUILD_DIR)/test_runtime_operators
	./$(BUILD_DIR)/test_runtime_operators

test: test_driver test_runtime

clean:
	rm -rf $(BUILD_DIR)
