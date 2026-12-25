#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: fixtures_test.sh TUNINGCHECK games/gilt_coast/tuning/bike.tuning engine/sim/bike/testdata/bad
# The game's tuning file reads, and its canonical text is the defaults', so it holds 0013's defaults. Each file in
# the bad directory, named CODE-what-LLINE.tuning, fails with CODE at line LINE. Every TUN code has a file, and so
# does each key out of range.
set -euo pipefail
check=$1 game=$2 bad=$3
tmp=${TEST_TMPDIR:-$(mktemp -d)}
fail() { echo "FAIL: $*"; exit 1; }

"$check" < "$game" > "$tmp/game" || fail "$game does not read: $(cat "$tmp/game")"
"$check" --defaults > "$tmp/defaults"
diff -u "$tmp/defaults" "$tmp/game" || fail "$game does not hold the defaults"
"$check" < "$tmp/game" > "$tmp/again" || fail "the canonical text does not read"
cmp -s "$tmp/game" "$tmp/again" || fail "the canonical text is not canonical"

seen=" "
for f in "$bad"/*.tuning; do
  name=$(basename "$f" .tuning)
  code=${name%%-*} line=${name##*-L}
  if "$check" < "$f" > "$tmp/out"; then fail "$name reads"; fi
  head -1 "$tmp/out" | grep -q "\"code\":\"$code\",.*\"line\":$line," \
    || fail "$name: not $code at line $line: $(cat "$tmp/out")"
  seen="$seen$code $name "
done
for code in TUN001 TUN002 TUN003 TUN004 TUN005; do
  [[ $seen == *" $code "* ]] || fail "no fixture for $code"
done
for key in v_max a_max brake drag turn_k lean_rate offroad_vmax grip_rate drift_rate; do
  [[ $seen == *" TUN005-$key-"* ]] || fail "no out-of-range fixture for $key"
done
echo "fixtures: ok"
