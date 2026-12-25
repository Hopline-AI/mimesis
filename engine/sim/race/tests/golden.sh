#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: golden.sh GOLDEN verify|noalloc
# Runs the race's golden tool (engine/sim/race/tests/golden) as a test: `verify` checks each of
# engine/sim/testdata/golden_{lap,melee,traffic,ai}.replay, and `noalloc` counts the allocator calls of 1,000 ticks
# of golden_lap. It passes if the tool exits 0 every time.
set -euo pipefail
golden=$1
data=engine/sim/testdata
case $2 in
  verify)
    for kind in lap melee traffic ai; do
      "$golden" verify "$kind" "$data/golden_$kind.replay"
    done
    ;;
  noalloc)
    "$golden" noalloc "$data/golden_lap.replay" "$data/golden_ai.replay"
    ;;
  *)
    echo "usage: golden.sh GOLDEN verify|noalloc"
    exit 2
    ;;
esac
