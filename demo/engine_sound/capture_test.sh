#!/bin/bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Runs demo/engine_sound headless with --capture and checks the WAV it writes and the mix's hash.
# Usage: capture_test.sh ENGINE_SOUND_BINARY
set -euo pipefail

out="$TEST_TMPDIR/engine.wav"
lines=$("$1" --headless --capture "$out")
want=$'ticks 600\npushed 0\nskipped 0\nfnv1a64 0xe1cb227304ea398f'
if [[ "$lines" != "$want" ]]; then
  printf 'engine_sound printed:\n%s\nnot:\n%s\n' "$lines" "$want" >&2
  exit 1
fi
# 44 bytes of header, then 480,000 stereo frames of 4 bytes.
size=$(wc -c < "$out")
if [[ "$size" -ne 1920044 ]]; then
  echo "the capture is $size bytes, not 1920044" >&2
  exit 1
fi
if [[ "$(head -c 4 "$out")" != RIFF ]]; then
  echo "the capture does not start with RIFF" >&2
  exit 1
fi
echo "ok"
