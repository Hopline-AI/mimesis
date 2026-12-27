#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Gilt Coast boots headless for 600 ticks with no allocation in any tick, and a second run gives the same state hash
# every 60 ticks (specs/0013-game-racer.md, "Crates and layout"; 0005's counting harness).
#   boot_test.sh BOOT
set -euo pipefail
boot=$1
first=$("$boot" games/gilt_coast)
second=$("$boot" games/gilt_coast)
if [[ $(wc -l <<< "$first") -ne 10 ]] || ! grep -qxE 'tick 600 state_hash 0x[0-9a-f]{16}' <<< "$first"; then
  echo "boot: not 10 lines of tick and state_hash, up to tick 600:" >&2
  echo "$first" >&2
  exit 1
fi
if [[ $first != "$second" ]]; then
  echo "boot: a second run gives other hashes" >&2
  diff <(echo "$first") <(echo "$second") >&2 || true
  exit 1
fi
if [[ $(awk '{print $4}' <<< "$first" | sort -u | wc -l) -ne 10 ]]; then
  echo "boot: the world stood still: two of the hashes are the same" >&2
  exit 1
fi
echo "$first"
