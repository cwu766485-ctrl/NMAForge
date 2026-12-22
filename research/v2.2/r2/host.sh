#!/bin/bash
set -eu
out=$(realpath "$1")
cd sw
make test BUILD_DIR="$(realpath --relative-to=. "$out")/host_r2"
gcc -g -std=c11 -O1 -Wall -Wextra -Werror -Iinclude -Ihal/mock ../research/v2.2/r2/host.c driver/nma_driver.c golden/nma_golden.c hal/mock/nma_hal_mock.c runtime/*.c operators/nma_ops_sfu.c -o "$out/host_r2/ln_test"
valgrind --error-exitcode=41 --leak-check=full "$out/host_r2/ln_test"
