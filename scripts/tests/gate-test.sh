#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests that CI can't silently skip Rattle: scripts/gate.sh fails without a required toolchain, and the gate job in
# .github/workflows/ci.yml sets one up and requires it. The gate runs from a throwaway repo root with stubs.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unset MIMESIS_BAZEL_CONFIG MIMESIS_REQUIRE_RATTLE

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }
says() { grep -qE -- "$1" <<< "$out" || fail "output lacks: $1"; }

mkdir -p "$tmp/repo/scripts/tests" "$tmp/bin"
cp "$root/scripts/gate.sh" "$tmp/repo/scripts/"
for stub in $(grep -oE 'scripts/[a-z0-9-]+\.sh' "$root/scripts/gate.sh" | sort -u) scripts/tests/stub-test.sh; do
  printf '#!/bin/sh\n' > "$tmp/repo/$stub"
done
echo 'exit 1' >> "$tmp/repo/scripts/rattle-env.sh" # no toolchain
printf '#!/bin/sh\n' > "$tmp/bin/shellcheck"
chmod +x "$tmp"/repo/scripts/*.sh "$tmp/bin/shellcheck"
export PATH="$tmp/bin:$PATH"

out="$("$tmp/repo/scripts/gate.sh" 2>&1)" || fail "gate.sh failed without a toolchain"
says 'skipped Rattle build'
says '^no bench/budgets.toml yet: skipped the budget check$'
if out="$(MIMESIS_REQUIRE_RATTLE=1 "$tmp/repo/scripts/gate.sh" 2>&1)"; then fail "gate.sh passed without the required toolchain"; fi
says '^no Rattle toolchain found and MIMESIS_REQUIRE_RATTLE=1$'

out="$(cat "$root/.github/workflows/ci.yml")"
says '^ +run: scripts/ci-setup\.sh$'
says '^ +MIMESIS_REQUIRE_RATTLE: 1$'
says '^ +MIMESIS_BAZEL_CONFIG: ci$'
says '^ +uses: actions/cache/restore@'
# A PR could plant a proof result in a cache that this job saves.
if grep -E 'actions/cache(/save)?@' <<< "$out"; then fail "the gate job saves a cache"; fi

echo "gate-test: ok"
