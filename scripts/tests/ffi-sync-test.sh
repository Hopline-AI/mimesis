#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests that engine/platform_ffi's extern block declares exactly the functions of platform/shim.h.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
header="$root/platform/shim.h" ffi="$root/engine/platform_ffi/src/lib.rt"

c="$(grep -oE '\bplat_[a-z0-9_]+\(' "$header" | tr -d '(' | sort -u)"
rattle="$(grep -oE '^ +safe fn plat_[a-z0-9_]+\(' "$ffi" | grep -oE 'plat_[a-z0-9_]+' | sort -u)"
[[ -n "$c" ]] || { echo "FAIL: no functions in $header" >&2; exit 1; }
if ! out="$(diff <(echo "$c") <(echo "$rattle"))"; then
  printf 'FAIL: the functions differ (< platform/shim.h, > engine/platform_ffi/src/lib.rt):\n%s\n' "$out" >&2
  exit 1
fi
echo "ffi-sync-test: ok"
