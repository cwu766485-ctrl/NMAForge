#!/usr/bin/env bash
set -euo pipefail
a=()
for arg in "$@"; do
 case "$arg" in
 */ai_tensor_sfu_core.v|*/ai_tensor_sfu_stream.v) a+=("$OUT/module_src/${arg##*/}");;
 *) a+=("$arg");;
 esac
done
exec vcs +define+AI_ENABLE_SFU_GELU_RQ "${a[@]}"
