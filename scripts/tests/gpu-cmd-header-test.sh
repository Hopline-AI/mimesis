#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests scripts/check-gpu-cmd-header.sh on throwaway copies of platform/gpu_cmd.h and engine/gpu_cmd: the committed
# files pass, and changing one constant, kind, vertex offset or FRAME_UNIFORMS word on either side fails with a
# message that names it.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
files=(scripts/check-gpu-cmd-header.sh platform/gpu_cmd.h engine/gpu_cmd/src/format.rt engine/gpu_cmd/src/writer.rt)

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }

fresh() {
  rm -rf "$tmp/repo"
  for f in "${files[@]}"; do
    mkdir -p "$tmp/repo/$(dirname "$f")"
    cp "$root/$f" "$tmp/repo/$f"
  done
}

# plant FILE OLD NEW MESSAGE: with OLD (found exactly once) replaced by NEW in FILE, the check fails and says MESSAGE.
plant() {
  fresh
  python3 - "$tmp/repo/$1" "$2" "$3" <<'EOF'
import sys
path, old, new = sys.argv[1:]
text = open(path).read()
if text.count(old) != 1:
    sys.exit("%s: %r is there %d times" % (path, old, text.count(old)))
open(path, "w").write(text.replace(old, new))
EOF
  if out="$("$tmp/repo/scripts/check-gpu-cmd-header.sh" 2>&1)"; then fail "passed with $1 changed: $2 -> $3"; fi
  grep -qF -- "$4" <<< "$out" || fail "output lacks: $4"
}

fresh
out="$("$tmp/repo/scripts/check-gpu-cmd-header.sh" 2>&1)" || fail "the committed files fail"
grep -qF "44 constants, 3 kinds, 4 vertex offsets, 14 FRAME_UNIFORMS words" <<< "$out" || fail "compared too little"

h=platform/gpu_cmd.h fmt=engine/gpu_cmd/src/format.rt w=engine/gpu_cmd/src/writer.rt
plant $h "#define GPU_CMD_OP_POST 0x30u" "#define GPU_CMD_OP_POST 0x31u" "GPU_CMD_OP_POST is 49, but $fmt says 48"
plant $fmt "pub const MESH_CAP: u32 = 1024;" "pub const MESH_CAP: u32 = 1023;" "GPU_CMD_MESH_CAP is 1024, but $fmt says 1023"
plant $h "(8u * 1024u * 1024u)" "(4u * 1024u * 1024u)" "GPU_CMD_UPLOAD_CAP is 4194304, but $fmt says 8388608"
plant $fmt "1 << 20;" "1 << 19;" "GPU_CMD_GENERATION_LIMIT is 1048576, but $fmt says 524288"
plant $h "#define GPU_CMD_LINE_WORDS 7u" "" "no GPU_CMD_LINE_WORDS, which $fmt says is 7"
plant $h "#define GPU_CMD_VERTEX_SIZE 28u" "#define GPU_CMD_VERTEX_SIZE 28u
#define GPU_CMD_EXTRA 1u" "GPU_CMD_EXTRA is 1, but $fmt has no EXTRA"
plant $h "#define GPU_CMD_KIND_MATERIAL 2u" "#define GPU_CMD_KIND_MATERIAL 3u" "GPU_CMD_KIND_MATERIAL is 3, but"
plant $fmt "Kind::Texture => 1," "Kind::Texture => 4," "GPU_CMD_KIND_TEXTURE is 1, but"
plant $h "GPU_CMD_AT(gpu_cmd_vertex, normal, 20)" "GPU_CMD_AT(gpu_cmd_vertex, normal, 16)" \
  "the offset of gpu_cmd_vertex.normal is 16, but $w says 20"
plant $w "            push_f32s(&mut self.buf, &vertex.pos);
            push_f32s(&mut self.buf, &vertex.uv);" "            push_f32s(&mut self.buf, &vertex.uv);
            push_f32s(&mut self.buf, &vertex.pos);" "the offset of gpu_cmd_vertex.pos is 0, but $w says 8"
plant $h "#define GPU_CMD_FU_FOG_ON 51u" "#define GPU_CMD_FU_FOG_ON 50u" "GPU_CMD_FU_FOG_ON is 50, but $w says 51"
plant $w "        push_f32s(buf, &u.ambient);
        push_u32(buf, 0);" "        push_f32s(buf, &u.ambient);" "GPU_CMD_FU_SUN_DIR is 40, but $w says 39"
plant $w "        push_f32(buf, u.time_s);" "        push_mystery(buf, u.time_s);" "a line this script can't read"
plant $fmt "    pub cos_inner: f32," "    pub cos_inner: f32,
    pub radius: f32," "GPU_CMD_FU_SPOT_WORDS is 12, but $w says 13"
echo "ok: check-gpu-cmd-header.sh"
