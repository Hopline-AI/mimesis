#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# spirv_val_test.sh DUMP MODULE.spv...: spirv.h holds every module the build compiled, byte for byte, and each one
# passes spirv-val for Vulkan 1.0.
set -euo pipefail
dump=$1
shift
out=${TEST_TMPDIR:-$(mktemp -d)}
n=$("$dump" "$out")
if [[ $n != "$#" ]]; then
  echo "spirv.h has $n modules; the build compiled $#" >&2
  exit 1
fi
for f in "$@"; do
  embedded="$out/$(basename "$f")"
  cmp "$f" "$embedded"
  spirv-val --target-env vulkan1.0 "$embedded"
done
echo "ok: $# modules"
