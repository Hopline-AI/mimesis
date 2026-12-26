#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Runs each GPU test given, which init with PLAT_GPU_DEBUG, and fails unless the Vulkan validation layer loaded and
# reported no error (specs/0008-platform.md). The layer prints its errors and the test carries on, so this reads them.
#   gpu_debug_test.sh <test>...
set -euo pipefail
for t in "$@"; do
  if ! out="$(VK_LOADER_DEBUG=layer "$t" 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "$t failed" >&2
    exit 1
  fi
  if ! grep -qF 'Insert instance layer "VK_LAYER_KHRONOS_validation"' <<< "$out"; then
    echo "$t: the Vulkan validation layer didn't load: install vulkan-validationlayers" >&2
    exit 1
  fi
  if grep -F "Validation Error" <<< "$out" >&2; then
    echo "$t: validation errors above" >&2
    exit 1
  fi
done
echo "ok: no validation errors in $#"
