#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: fixtures_test.sh PNGCHECK testdata/expected.txt
# Every file in testdata/pngsuite/ and testdata/crafted/ has a line in expected.txt (made by make_fixtures.py), and
# pngcheck prints exactly that line's rest for it: `ok W H CRC32` or the PNG code. Every PNG code has such a file.
set -euo pipefail
check=$1
expected=$2
data=$(dirname "$expected")
fail() { echo "FAIL: $*"; exit 1; }

count=0
seen=" "
while read -r file want; do
  [[ -f "$data/$file" ]] || fail "$file is listed but missing"
  got=$("$check" < "$data/$file") || true
  [[ "$got" == "$want" ]] || fail "$file: expected '$want', got '$got'"
  seen="$seen${want%% *} "
  count=$((count + 1))
done < "$expected"
for f in "$data"/pngsuite/*.png "$data"/crafted/*.png; do
  grep -q "^${f#"$data"/} " "$expected" || fail "${f#"$data"/} has no line in expected.txt"
done
for code in PNG001 PNG002 PNG003 PNG004 PNG005 PNG006 PNG007 PNG008 PNG009 PNG010; do
  [[ $seen == *" $code "* ]] || fail "no fixture for $code"
done
[[ $count -ge 190 ]] || fail "only $count fixtures"
echo "fixtures: $count ok"
