#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# `gilt_coast_headless headless games/gilt_coast --ticks 600 --no-render` prints the tick and one state hash, the
# same on a second run (specs/0013-game-racer.md, "Crates and layout").
#   headless_test.sh GILT_COAST_HEADLESS
set -euo pipefail
bin=$1
first=$("$bin" headless games/gilt_coast --ticks 600 --no-render)
second=$("$bin" headless games/gilt_coast --ticks 600 --no-render)
if [[ $(head -n 1 <<< "$first") != "tick 600" ]] || ! grep -qxE 'state_hash 0x[0-9a-f]{16}' <<< "$first"; then
  echo "headless: not a tick and a state hash:" >&2
  echo "$first" >&2
  exit 1
fi
if [[ $first != "$second" ]]; then
  echo "headless: a second run gives another hash: $second" >&2
  exit 1
fi
json=$("$bin" --json headless games/gilt_coast --ticks 600 --no-render)
hash=$(awk '/^state_hash/ {print $2}' <<< "$first")
if [[ $json != "{\"tick\":600,\"state_hash\":\"$hash\",\"screenshots\":[]}" ]]; then
  echo "headless --json: $json" >&2
  exit 1
fi
# A directory without the game's data is CLI004, naming the file.
status=0
"$bin" headless "${TEST_TMPDIR:-/tmp}/nowhere" --ticks 5 2> "${TEST_TMPDIR:-/tmp}/err" || status=$?
if [[ $status -ne 1 ]] || ! grep -q "error CLI004: the game's \`tuning/bike.tuning\` doesn't load" "${TEST_TMPDIR:-/tmp}/err"; then
  echo "headless on a directory without the game: exit $status, $(cat "${TEST_TMPDIR:-/tmp}/err")" >&2
  exit 1
fi
echo "$first"
