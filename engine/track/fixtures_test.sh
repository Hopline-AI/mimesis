#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: fixtures_test.sh TRACKCHECK testdata/coast_loop.track
# The example parses and samples, its canonical text is coast_loop.canonical.track and reads back as itself, and
# every file in testdata/bad/ fails with the code its name starts with. Every syntax-level and geometric code has at
# least one such file.
set -euo pipefail
check=$1
data=$(dirname "$2")
tmp=${TEST_TMPDIR:-$(mktemp -d)}
fail() { echo "FAIL: $*"; exit 1; }

"$check" < "$data/coast_loop.track" > "$tmp/canonical" || fail "coast_loop.track does not build: $(cat "$tmp/canonical")"
diff -u "$data/coast_loop.canonical.track" "$tmp/canonical" || fail "coast_loop.track's canonical text changed"
"$check" < "$tmp/canonical" > "$tmp/again" || fail "the canonical text does not parse"
cmp -s "$tmp/canonical" "$tmp/again" || fail "the canonical text is not canonical"

seen=" "
for f in "$data"/bad/*.track; do
  name=$(basename "$f")
  code=${name%%-*}
  if "$check" < "$f" > "$tmp/out"; then fail "$name parses"; fi
  grep -q "\"code\":\"$code\"" "$tmp/out" || fail "$name: no $code in $(cat "$tmp/out")"
  seen="$seen$code "
done
for code in TRK001 TRK002 TRK003 TRK004 TRK005 TRK006 TRK010 TRK011 TRK012 TRK013 TRK020 TRK021 TRK022; do
  [[ $seen == *" $code "* ]] || fail "no fixture for $code"
done
echo "fixtures: ok"
