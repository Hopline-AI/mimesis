#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Rewrites demo/cube/golden/cube_t60.txt from a run on this machine's lavapipe, and leaves the PNG beside it as
# cube_t60.png for a look (not committed). A changed golden file is an owner-reviewed change.
#   bazel run //demo/cube:golden_test.regen
set -euo pipefail
if [[ -z "${BUILD_WORKSPACE_DIRECTORY:-}" ]]; then
  echo "run it with: bazel run //demo/cube:golden_test.regen" >&2
  exit 2
fi
dir="$BUILD_WORKSPACE_DIRECTORY/demo/cube/golden"
"$1" --headless --shot "$dir/cube_t60.png" > "$dir/cube_t60.txt"
cat "$dir/cube_t60.txt"
