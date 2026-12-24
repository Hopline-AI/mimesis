#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: fixtures_test.sh SCENECHECK testdata/good/example.scene
# Every file in testdata/good/ parses to its twin in testdata/canonical/, which parses to itself, so
# write(read(write(doc))) is write(doc) byte for byte. Every file in testdata/bad/ fails with the code its name
# starts with. The same holds for scenes loaded into a world, below, and every SCN code has a failing file.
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
# Scenes loaded into a world, with the prefabs in load/prefabs/: every file in load/good/ saves as its twin in
# load/saved/, which loads and saves as itself, and every file in load/bad/ fails with the code its name starts with.
load="$data/load"
prefabs=$(cd "$load" && echo prefabs/*.scene)
loaded=0
for f in "$load"/good/*.scene; do
  name=$(basename "$f")
  # shellcheck disable=SC2086
  "$check" --load "$load" "good/$name" $prefabs > "$tmp/saved" || fail "$name does not load: $(cat "$tmp/saved")"
  diff -u "$load/saved/$name" "$tmp/saved" || fail "$name's saved text changed"
  "$check" --load "$load" "saved/$name" > "$tmp/again" || fail "$name's saved text does not load"
  cmp -s "$tmp/saved" "$tmp/again" || fail "$name's saved text is not canonical"
  loaded=$((loaded + 1))
done
[[ $loaded -ge 2 ]] || fail "only $loaded good scenes to load"
for f in "$load"/bad/*.scene; do
  name=$(basename "$f")
  code=${name%%-*}
  # shellcheck disable=SC2086
  if "$check" --load "$load" "bad/$name" $prefabs > "$tmp/out"; then fail "$name loads"; fi
  grep -q "\"code\":\"$code\"" "$tmp/out" || fail "$name: no $code in $(cat "$tmp/out")"
  seen="$seen$code "
done
for n in $(seq -w 1 20); do
  [[ $seen == *" SCN0$n "* ]] || fail "no fixture for SCN0$n"
done
for code in ECS001 ECS002 ECS003; do
  [[ $seen == *" $code "* ]] || fail "no fixture for $code"
done
echo "fixtures: ok"
