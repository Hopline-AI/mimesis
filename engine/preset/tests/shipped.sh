#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: shipped.sh PRESETCHECK presets/dusk_gold.preset presets/test_neutral.preset
# Both shipped presets read (specs/0011-quality-guardrails.md). dusk_gold's palette is the spec's default palette,
# 32 unique colours in the table's order, with fog; test_neutral is 16 greys with no fog and no dither.
set -euo pipefail
check=$1 dusk=$2 neutral=$3
fail() { echo "FAIL: $*"; exit 1; }

# The table in "The default palette (32 colours)", ramp by ramp.
default="#0b0d17 #141a2e #1e2742 #2b3657 #3d4a6e #56628a \
#0f2a33 #164552 #22606b #3a7f80 \
#1c130e #2e1f15 #4a3121 #6b4a2e #8c6a43 #a88a5c \
#5e3b12 #8a5a17 #b8801f #d9a536 #f0c75e #fae3a0 \
#7a2a17 #a8401c #d2642a #ee8f45 \
#3a3a40 #55555c #8a8a90 #c9c3b4 #f4efe2 \
#c23b3b"

out=$("$check" < "$dusk") || fail "dusk_gold.preset does not read: $out"
[[ $(sed -n 1p <<< "$out") == "palette $default" ]] || fail "dusk_gold's palette is not the default palette: $out"
[[ $(tr ' ' '\n' <<< "$default" | sort -u | grep -c '#') == 32 ]] || fail "the default palette has a repeated colour"
[[ $(sed -n 2p <<< "$out") == "fog on" ]] || fail "dusk_gold has no fog"

greys=""
for g in 00 11 22 33 44 55 66 77 88 99 aa bb cc dd ee ff; do greys="$greys #$g$g$g"; done
out=$("$check" < "$neutral") || fail "test_neutral.preset does not read: $out"
[[ $out == "palette$greys"$'\n'"fog off"$'\n'"dither 0" ]] || fail "test_neutral is not 16 greys without fog and dither: $out"
echo "shipped presets: ok"
