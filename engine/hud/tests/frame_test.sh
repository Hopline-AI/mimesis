#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: frame_test.sh HUDFRAME GPU_CMD_DUMP FONT
# FONT (m5x7) parses to 95 glyphs. The HUD frame passes the C validator, with the billboard in one scene-pass
# DRAW_QUADS and the text, bar and sprite in two overlay ones (the atlas's quads, then white's). Rendered headless,
# every pixel is what the quads paint; hud.png is left in the test's outputs.
set -euo pipefail
tmp=${TEST_TMPDIR:-$(mktemp -d)}
out=${TEST_UNDECLARED_OUTPUTS_DIR:-$tmp}
fail() { echo "FAIL: $*"; exit 1; }
glyphs=$("$1" font "$3") || fail "the font does not parse"
[[ $glyphs == "95 glyphs" ]] || fail "the font has $glyphs, not 95"
"$1" frame "$3" > "$tmp/frame.bin" || fail "hudframe frame failed"
"$2" "$tmp/frame.bin" > "$tmp/frame.txt" || fail "the frame does not validate: $(cat "$tmp/frame.txt")"
quads=$(grep -E '^@[0-9]+ DRAW_QUADS ' "$tmp/frame.txt" | cut -d' ' -f3-)
want="texture 0x0 space 0 count 1
texture 0x1 space 1 count 12
texture 0x0 space 1 count 3"
[[ $quads == "$want" ]] || fail "the DRAW_QUADS records are: $quads"
"$1" shot "$3" "$out" || fail "the rendered HUD is not what its quads paint"
[[ "$(head -c 8 "$out/hud.png" | od -An -tx1 | tr -d ' \n')" == 89504e470d0a1a0a ]] || fail "hud.png is not a PNG"
echo "hud frame: ok"
