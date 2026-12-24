#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: fixtures_test.sh SCENECHECK testdata/good/example.scene
# Every file in testdata/good/ parses to its twin in testdata/canonical/, which parses to itself, so
# write(read(write(doc))) is write(doc) byte for byte. Every file in testdata/bad/ fails with the code its name
# starts with, and every SCN code the parser reports has such a file.
set -euo pipefail
check=$1
data=$(dirname "$(dirname "$2")")
tmp=${TEST_TMPDIR:-$(mktemp -d)}
fail() { echo "FAIL: $*"; exit 1; }

good=0
for f in "$data"/good/*.scene; do
  name=$(basename "$f")
  "$check" < "$f" > "$tmp/canonical" || fail "$name does not parse: $(cat "$tmp/canonical")"
  diff -u "$data/canonical/$name" "$tmp/canonical" || fail "$name's canonical text changed"
  "$check" < "$tmp/canonical" > "$tmp/again" || fail "$name's canonical text does not parse"
  cmp -s "$tmp/canonical" "$tmp/again" || fail "$name's canonical text is not canonical"
  good=$((good + 1))
done
[[ $good -ge 6 ]] || fail "only $good good fixtures"

seen=" "
for f in "$data"/bad/*.scene; do
  name=$(basename "$f")
  code=${name%%-*}
  if "$check" < "$f" > "$tmp/out"; then fail "$name parses"; fi
  grep -q "\"code\":\"$code\"" "$tmp/out" || fail "$name: no $code in $(cat "$tmp/out")"
  seen="$seen$code "
done
for code in SCN001 SCN002 SCN003 SCN004 SCN005 SCN006 SCN007 SCN008; do
  [[ $seen == *" $code "* ]] || fail "no fixture for $code"
done
echo "fixtures: ok"
