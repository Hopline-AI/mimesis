#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: upload_frame.sh UPLOADFRAME GPU_CMD_DUMP
# The frame Resources writes for a cube, a texture and a material passes the C validator, and holds one record of
# each upload and one draw.
set -euo pipefail
tmp=${TEST_TMPDIR:-$(mktemp -d)}
fail() { echo "FAIL: $*"; exit 1; }
"$1" > "$tmp/frame.bin" || fail "uploadframe failed"
"$2" "$tmp/frame.bin" > "$tmp/frame.txt" || fail "the frame does not validate"
for op in MESH_CREATE TEXTURE_CREATE MATERIAL_SET DRAW_MESH; do
  [[ $(grep -cE "^@[0-9]+ $op " "$tmp/frame.txt") == 1 ]] || fail "not one $op in: $(cat "$tmp/frame.txt")"
done
echo "upload frame: ok"
