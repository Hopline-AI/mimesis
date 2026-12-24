#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests that platform/shim.h is the ABI in specs/0008-platform.md: every line of the spec's shim.h block verbatim, no
# function that the block doesn't declare and no plat_file_ function at all, and the event, key, pad button and axis
# codes of the spec's prose with their values.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
spec="$root/specs/0008-platform.md" header="$root/platform/shim.h"

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }

block="$(awk '/^### `platform\/shim\.h`$/ { s = 1; next } s && /^```c$/ { c = 1; next } c && /^```$/ { exit } c { print }' "$spec")"
[[ -n "$block" ]] || fail "no shim.h code block in $spec"
while IFS= read -r line; do
  [[ -z "$line" ]] || grep -qxF -- "$line" "$header" || fail "platform/shim.h lacks this line of the spec: $line"
done <<< "$block"

out="$(grep -n plat_file_ "$header")" && fail "platform/shim.h has a file function, but Rattle's std::fs does file IO:"
functions() { grep -oE 'plat_[a-z0-9_]+\(' | sort -u; }
out="$(diff <(functions <<< "$block") <(functions < "$header"))" || fail "the functions differ (< spec, > platform/shim.h):"

# code NAME VALUE: platform/shim.h gives PLAT_NAME the value VALUE
code() { grep -qE "(^|[ {,])PLAT_$1 = $2[ ,}]" "$header" || fail "platform/shim.h lacks PLAT_$1 = $2"; }
n=1; for c in KEY_DOWN KEY_UP PAD_DOWN PAD_UP PAD_AXIS PAD_ADDED PAD_REMOVED QUIT RESIZE FOCUS; do code "EV_$c" $((n++)); done
n=1; for c in LEFT RIGHT UP DOWN SPACE RETURN ESCAPE TAB BACKSPACE LSHIFT LCTRL LALT {A..Z} {0..9} F{1..12}; do
  code "KEY_$c" $((n++))
done
n=1; for c in SOUTH EAST WEST NORTH BACK START LSHOULDER RSHOULDER DPAD_UP DPAD_DOWN DPAD_LEFT DPAD_RIGHT LSTICK RSTICK; do
  code "PAD_$c" $((n++))
done
n=1; for c in LX LY RX RY LT RT; do code "AXIS_$c" $((n++)); done

echo "shim-header-test: ok"
