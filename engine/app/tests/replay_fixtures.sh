#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: replay_fixtures.sh INPUTCHECK testdata/good/digital.replay
# Every replay in testdata/good/ reads and is already canonical. Every file in testdata/bad/ fails with the code its
# name starts with, and each code a replay file alone can show has such a file (specs/0005-ecs-scene.md, "Replay").
set -euo pipefail
check=$1
digital=$2
data=$(dirname "$(dirname "$digital")")
tmp=${TEST_TMPDIR:-$(mktemp -d)}
fail() { echo "FAIL: $*"; exit 1; }

good=0
for f in "$data"/good/*.replay; do
  name=$(basename "$f")
  "$check" < "$f" > "$tmp/canonical" || fail "$name does not read: $(cat "$tmp/canonical")"
  cmp -s "$f" "$tmp/canonical" || fail "$name is not canonical"
  good=$((good + 1))
done
[[ $good -ge 2 ]] || fail "only $good good replays"

# A 1,200-tick recording with no analog input: no `a` fields, an `h` line every 60 ticks.
grep -qx 'ticks 1200' "$digital" || fail "digital.replay is not 1,200 ticks"
if grep -q ' a' "$digital"; then fail "digital.replay has an a field"; fi
[[ $(grep -c '^h ' "$digital") -eq 20 ]] || fail "digital.replay does not have 20 h lines"

seen=" "
for f in "$data"/bad/*.replay; do
  name=$(basename "$f")
  code=${name%%-*}
  if "$check" < "$f" > "$tmp/out"; then fail "$name reads"; fi
  grep -q "\"code\":\"$code\"" "$tmp/out" || fail "$name: no $code in $(cat "$tmp/out")"
  seen="$seen$code "
done
for code in RPL001 RPL002 RPL003; do
  [[ $seen == *" $code "* ]] || fail "no fixture for $code"
done
echo "replay fixtures: ok"
