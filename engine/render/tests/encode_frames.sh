#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: encode_frames.sh ENCODEFRAME GPU_CMD_DUMP
# A seeded 500-entity scene encodes to the same bytes twice (encodeframe checks that), the same scene built through
# another spawn history encodes to those bytes too, and both frames pass the C validator.
set -euo pipefail
tmp=${TEST_TMPDIR:-$(mktemp -d)}
fail() { echo "FAIL: $*"; exit 1; }
"$1" seeded > "$tmp/seeded.bin" || fail "encodeframe seeded failed"
"$1" reordered > "$tmp/reordered.bin" || fail "encodeframe reordered failed"
cmp -s "$tmp/seeded.bin" "$tmp/reordered.bin" || fail "another spawn history encodes to other bytes"
for f in seeded reordered; do
  "$2" "$tmp/$f.bin" > "$tmp/$f.txt" || fail "the $f frame does not validate"
done
draws=$(grep -cE '^@[0-9]+ DRAW_MESH ' "$tmp/seeded.txt" || true)
(( draws > 100 && draws < 500 )) || fail "expected some but not all 500 meshes drawn, got $draws"
echo "encode frames: ok, $draws draws"
