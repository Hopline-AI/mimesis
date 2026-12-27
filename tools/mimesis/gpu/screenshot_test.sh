#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Usage: screenshot_test.sh SHOTGAME GAME_DIR
# `screenshot` writes a PNG of the internal size times --scale and its sidecar JSON, and the same inputs give the same
# sha256; `headless --screenshot` writes one PNG per tick asked for, and the shot at a tick is the one `screenshot`
# takes. The frame is not one flat colour: the scene's sky is a gradient.
set -euo pipefail
bin=$1 dir=$2
tmp=${TEST_TMPDIR:-$(mktemp -d)}
fail() { echo "FAIL: $*"; exit 1; }
size() { python3 -c 'import struct, sys; d = open(sys.argv[1], "rb").read(24); print(*struct.unpack(">II", d[16:24]))' "$1"; }

"$bin" screenshot "$dir" --tick 30 --out "$tmp/a.png" > "$tmp/out.txt" || fail "screenshot exited $?: $(cat "$tmp/out.txt")"
grep -q "^screenshot $tmp/a.png$" "$tmp/out.txt" || fail "screenshot didn't print the PNG's path"
[[ $(size "$tmp/a.png") == "480 270" ]] || fail "a.png is $(size "$tmp/a.png"), not 480 270"
python3 - "$tmp/a.png.json" <<'PY' || fail "the sidecar is wrong: $(cat "$tmp/a.png.json")"
import json, sys
s = json.load(open(sys.argv[1]))
assert s["tick"] == 30 and s["scale"] == 1 and s["hud_boxes"] == [], s
assert s["camera"]["pos"] == [0, 6, 30] and s["camera"]["target"] == [0, 4, 0], s
PY
"$bin" screenshot "$dir" --tick 30 --out "$tmp/b.png" > /dev/null || fail "the second screenshot failed"
[[ $(sha256sum < "$tmp/a.png") == $(sha256sum < "$tmp/b.png") ]] || fail "the same screenshot gives another sha256"
python3 - "$tmp/a.png" <<'PY' || fail "the frame is one flat colour"
import sys, zlib
d = open(sys.argv[1], "rb").read()
i, idat = 8, b""
while i < len(d):
    n = int.from_bytes(d[i:i + 4], "big")
    if d[i + 4:i + 8] == b"IDAT":
        idat += d[i + 8:i + 8 + n]
    i += 12 + n
raw = zlib.decompress(idat)
row = 1 + 480 * 4
assert raw[1:5] != raw[269 * row + 1:269 * row + 5], "top and bottom rows match"
PY

"$bin" screenshot "$dir" --tick 30 --out "$tmp/big.png" --scale 2 --camera orbit > /dev/null || fail "--scale 2 --camera orbit failed"
[[ $(size "$tmp/big.png") == "960 540" ]] || fail "big.png is $(size "$tmp/big.png"), not 960 540"

"$bin" --json headless "$dir" --ticks 30 --screenshot 0:"$tmp/h0.png" --screenshot 30:"$tmp/h30.png" > "$tmp/h.json" \
  || fail "headless --screenshot exited $?"
python3 - "$tmp" <<'PY' || fail "headless --screenshot printed $(cat "$tmp/h.json")"
import json, sys
t = sys.argv[1]
d = json.load(open(t + "/h.json"))
assert d["tick"] == 30 and d["screenshots"] == [t + "/h0.png", t + "/h30.png"], d
assert json.load(open(t + "/h0.png.json"))["tick"] == 0
PY
[[ $(sha256sum < "$tmp/h30.png") == $(sha256sum < "$tmp/a.png") ]] || fail "headless's shot at tick 30 isn't screenshot's"
# A PNG that can't be written is CLI005, exit 1, and no result on stdout.
status=0
"$bin" screenshot "$dir" --tick 1 --out "$tmp/none/x.png" > "$tmp/o.txt" 2> "$tmp/e.txt" || status=$?
[[ $status == 1 ]] && grep -q CLI005 "$tmp/e.txt" && [[ ! -s $tmp/o.txt ]] \
  || fail "an unwritable --out exited $status with stdout '$(cat "$tmp/o.txt")' and stderr '$(cat "$tmp/e.txt")'"
echo "screenshot: ok, sha256 $(sha256sum < "$tmp/a.png" | cut -c1-16)"
