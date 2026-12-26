#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests the stack check that binaries on the platform make first (specs/0008-platform.md): under `ulimit -s 4096`
# abi_check exits non-zero with a PLT001 line, and under 8192 it prints the ABI version 1. Takes the binary, by
# default bazel-bin/engine/platform_ffi/abi_check, and skips if it isn't built: the gate runs this before Bazel, and
# //engine/platform_ffi:stack_limit runs it again on the built binary.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
bin="${1:-$root/bazel-bin/engine/platform_ffi/abi_check}"
if [[ ! -x "$bin" ]]; then
  echo "stack-limit-test: skipped, $bin isn't built (bazel build //engine/platform_ffi:abi_check)"
  exit 0
fi

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }

if out="$(ulimit -s 4096 && "$bin" 2>&1)"; then fail "abi_check ran under ulimit -s 4096:"; fi
grep -q '"code":"PLT001"' <<< "$out" || fail "no PLT001 diagnostic under ulimit -s 4096:"
out="$(ulimit -s 8192 && "$bin" 2>&1)" || fail "abi_check failed under ulimit -s 8192:"
[[ "$out" == 1 ]] || fail "abi_check didn't print just the ABI version 1:"

echo "stack-limit-test: ok"
