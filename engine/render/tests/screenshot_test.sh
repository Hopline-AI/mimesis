#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Runs the screenshot program headless on lavapipe. It checks the readback and both scales itself, and leaves
# shot.png and shot.png.json in the test's outputs; this checks that both are there and what they start with.
#   screenshot_test.sh SHOT
set -euo pipefail
out="${TEST_UNDECLARED_OUTPUTS_DIR:-$TEST_TMPDIR}"
"$1" "$out"
if [[ "$(head -c 8 "$out/shot.png" | od -An -tx1 | tr -d ' \n')" != 89504e470d0a1a0a ]]; then
  echo "shot.png is not a PNG" >&2
  exit 1
fi
grep -q '^{"tick":1,"camera":{' "$out/shot.png.json" || { echo "shot.png.json is not the sidecar" >&2; exit 1; }
