#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The 60th frame of demo/cube on lavapipe must match golden/cube_t60.txt exactly: its size, the fnv1a64 of its
# RGBA bytes, and the driver line (specs/0008-platform.md, "Headless mode"). The PNG goes to the test's outputs.
#   golden_test.sh CUBE GOLDEN
set -euo pipefail
cube=$1
golden=$2
out="${TEST_UNDECLARED_OUTPUTS_DIR:-$TEST_TMPDIR}"
"$cube" --headless --shot "$out/cube.png" > "$TEST_TMPDIR/got"
if [[ "$(head -c 8 "$out/cube.png" | od -An -tx1 | tr -d ' \n')" != 89504e470d0a1a0a ]]; then
  echo "cube.png is not a PNG" >&2
  exit 1
fi
line() { grep "^$1 " "$2" || true; }
if [[ "$(line driver "$golden")" != "$(line driver "$TEST_TMPDIR/got")" ]]; then
  echo "lavapipe changed; regenerate with \`bazel run //demo/cube:golden_test.regen\`" >&2
  echo "  golden: $(line driver "$golden")" >&2
  echo "  got:    $(line driver "$TEST_TMPDIR/got")" >&2
  exit 1
fi
for key in size fnv1a64; do
  if [[ "$(line "$key" "$golden")" != "$(line "$key" "$TEST_TMPDIR/got")" ]]; then
    echo "the frame differs from golden/cube_t60.txt: $key is '$(line "$key" "$TEST_TMPDIR/got")'," \
      "not '$(line "$key" "$golden")'; the PNG is in the test's outputs" >&2
    exit 1
  fi
done
cat "$TEST_TMPDIR/got"
