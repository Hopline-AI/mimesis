#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# A headless game binary loads no libSDL3 and no libvulkan, so it runs with neither installed
# (specs/0013-game-racer.md, "Crates and layout"). ldd lists what it loads; a static binary loads nothing.
#   headless-deps-test.sh BINARY
# With no BINARY it tests itself, as the gate runs every scripts/tests/*-test.sh: a fake ldd stands in for the
# binary's list.
set -euo pipefail
if (( $# == 0 )); then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  fake() { printf '#!/bin/sh\nprintf "\\t%s => /lib/%s\\n"\n' "$1" "$1" > "$tmp/ldd"; chmod +x "$tmp/ldd"; }
  fake libc.so.6
  PATH="$tmp:$PATH" bash "$0" "$0" > /dev/null || { echo "headless-deps-test: a binary without SDL3 failed" >&2; exit 1; }
  for lib in libSDL3.so.0 libvulkan.so.1; do
    fake "$lib"
    if PATH="$tmp:$PATH" bash "$0" "$0" > /dev/null 2>&1; then
      echo "headless-deps-test: a binary loading $lib passed" >&2
      exit 1
    fi
  done
  echo "headless-deps-test: ok"
  exit 0
fi
bin=$1
[[ -x $bin ]] || { echo "headless-deps: $bin is not an executable" >&2; exit 1; }
listed=$(ldd "$bin" 2>&1 || true)
if grep -qE 'libSDL3|libvulkan' <<< "$listed"; then
  echo "headless-deps: $bin loads SDL3 or Vulkan:" >&2
  grep -E 'libSDL3|libvulkan' <<< "$listed" >&2
  exit 1
fi
echo "$listed"
