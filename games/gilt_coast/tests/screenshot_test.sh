#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Usage: screenshot_test.sh GILT_COAST GILT_COAST_HEADLESS
# gilt_coast renders the attract race at tick 60 offscreen: a 480 x 270 PNG and its sidecar, the same sha256 twice,
# and the same PNG from `headless --screenshot`, whose state hash is gilt_coast_headless's. gilt_coast_headless renders
# nothing and says so.
set -euo pipefail
gc=$1 headless=$2
tmp=${TEST_TMPDIR:-$(mktemp -d)}
fail() { echo "FAIL: $*"; exit 1; }
size() { python3 -c 'import struct, sys; d = open(sys.argv[1], "rb").read(24); print(*struct.unpack(">II", d[16:24]))' "$1"; }
sha() { sha256sum < "$1" | cut -d' ' -f1; }

"$gc" screenshot games/gilt_coast --tick 60 --out "$tmp/a.png" > /dev/null || fail "gilt_coast screenshot exited $?"
[[ $(size "$tmp/a.png") == "480 270" ]] || fail "a.png is $(size "$tmp/a.png")"
grep -q '^{"tick":60,' "$tmp/a.png.json" || fail "the sidecar is $(cat "$tmp/a.png.json")"
"$gc" screenshot games/gilt_coast --tick 60 --out "$tmp/b.png" > /dev/null || fail "the second screenshot failed"
[[ $(sha "$tmp/a.png") == $(sha "$tmp/b.png") ]] || fail "the same screenshot gives another sha256"

"$gc" headless games/gilt_coast --ticks 60 --screenshot 60:"$tmp/c.png" > "$tmp/gc.txt" || fail "headless --screenshot exited $?"
"$headless" headless games/gilt_coast --ticks 60 > "$tmp/h.txt" || fail "gilt_coast_headless headless exited $?"
[[ $(head -2 "$tmp/gc.txt") == $(cat "$tmp/h.txt") ]] || fail "the hashes differ: $(cat "$tmp/gc.txt") and $(cat "$tmp/h.txt")"
[[ $(sha "$tmp/c.png") == $(sha "$tmp/a.png") ]] || fail "headless's shot at tick 60 isn't screenshot's"

status=0
"$headless" screenshot games/gilt_coast --tick 60 --out "$tmp/d.png" 2> "$tmp/e.txt" > /dev/null || status=$?
[[ $status == 2 ]] && grep -q 'CLI001.*renders nothing' "$tmp/e.txt" && [[ ! -e $tmp/d.png ]] \
  || fail "gilt_coast_headless screenshot exited $status: $(cat "$tmp/e.txt")"
echo "gilt_coast screenshot: ok, sha256 $(sha "$tmp/a.png" | cut -c1-16)"
