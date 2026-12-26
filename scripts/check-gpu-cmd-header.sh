#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# platform/gpu_cmd.h mirrors the gpu_cmd format that engine/gpu_cmd owns (specs/0007-render-audio.md). This fails
# when the header and the Rattle side disagree on:
#   - a constant: each `pub const X` of format.rt is GPU_CMD_X in the header with the same value, and the header
#     defines no GPU_CMD_ constant that format.rt doesn't have;
#   - a DESTROY kind: GPU_CMD_KIND_X is Kind::X's code;
#   - a vertex field offset: gpu_cmd_vertex's _Static_asserts against the order in which writer.rt writes a
#     Vertex's fields, and their sizes in format.rt;
#   - a FRAME_UNIFORMS word: GPU_CMD_FU_X against the word where writer.rt's frame_uniforms puts field x.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - platform/gpu_cmd.h engine/gpu_cmd/src/format.rt engine/gpu_cmd/src/writer.rt <<'EOF'
import ast
import re
import sys

header_path, format_path, writer_path = sys.argv[1:]
header, fmt, writer = (open(p).read() for p in sys.argv[1:])
problems = []


def value(expr):
    """An integer literal or arithmetic on them, in C (8u, 0xFFFu) or Rattle (0x3143_474D) spelling."""
    expr = re.sub(r"\b(0[xX][0-9A-Fa-f]+|\d+)[uU]\b", r"\1", expr.replace("_", ""))
    tree = ast.parse(expr.strip(), mode="eval")
    ok = (ast.Expression, ast.BinOp, ast.Constant, ast.Add, ast.Sub, ast.Mult, ast.LShift, ast.BitOr)
    if not all(isinstance(n, ok) for n in ast.walk(tree)):
        raise ValueError(expr)
    return eval(compile(tree, "<value>", "eval"), {"__builtins__": {}})


def struct(name):
    """The fields of a format.rt struct, in order, as (field, element type, count)."""
    body = re.search(r"pub struct %s \{(.*?)\n\}" % name, fmt, re.S)
    if not body:
        sys.exit("%s: no struct %s" % (format_path, name))
    fields = []
    for field, ty in re.findall(r"pub (\w+): ([^,\n]+),", body.group(1)):
        array = re.fullmatch(r"\[(\w+); (\d+)\]", ty)
        fields.append((field, array.group(1), int(array.group(2))) if array else (field, ty, 1))
    return fields


def block(start, end):
    i = writer.find(start)
    j = writer.find(end, i)
    if i < 0 or j < 0:
        sys.exit("%s: can't find %r ... %r" % (writer_path, start, end))
    return [line.strip() for line in writer[i:j].splitlines()[1:]]


def compare(label, ours, theirs, where):
    """Both sides name the same things with the same numbers; `label % name` is how the header spells one."""
    for name in sorted(set(ours) | set(theirs)):
        if name not in ours:
            problems.append("%s: no %s, which %s says is %d" % (header_path, label % name, where, theirs[name]))
        elif name not in theirs:
            problems.append("%s: %s is %d, but %s has no %s" % (header_path, label % name, ours[name], where, name))
        elif ours[name] != theirs[name]:
            problems.append("%s: %s is %d, but %s says %d" % (header_path, label % name, ours[name], where,
                                                              theirs[name]))


defines = {name: value(v) for name, v in re.findall(r"^#define GPU_CMD_(\w+)\s+([^/\n]+)", header, re.M)}
kinds = {n: v for n, v in defines.items() if n.startswith("KIND_")}
fu = {n: v for n, v in defines.items() if n.startswith("FU_")}
consts = {n: v for n, v in defines.items() if n not in kinds and n not in fu}

compare("GPU_CMD_%s", consts,
        {name: value(v) for name, v in re.findall(r"^pub const (\w+): \w+ = ([^;]+);", fmt, re.M)}, format_path)
compare("GPU_CMD_%s", kinds,
        {"KIND_" + k.upper(): int(v) for k, v in re.findall(r"Kind::(\w+) => (\d+)", fmt)}, format_path + " Kind::code")

# Vertex: the fields in the order writer.rt's mesh_create writes them, each its size in bytes.
size = {"f32": 4, "u32": 4, "i8": 1, "u8": 1, "u16": 2}
vertex = {f: size[t] * n for f, t, n in struct("Vertex")}
offsets, at = {}, 0
for line in block("for vertex in verts {", "for index in indices"):
    for field in re.findall(r"vertex\.(\w+)", line):
        if field not in offsets:
            offsets[field] = at
            at += vertex[field]
if sorted(offsets) != sorted(vertex) or at != consts.get("VERTEX_SIZE"):
    problems.append("%s: writes Vertex fields %s, %d bytes; format.rt has %s" % (writer_path, offsets, at, vertex))
asserted = {f: int(o) for f, o in re.findall(r"GPU_CMD_AT\(gpu_cmd_vertex, (\w+), (\d+)\)", header)}
compare("the offset of gpu_cmd_vertex.%s", asserted, offsets, writer_path)

# FRAME_UNIFORMS: the word where frame_uniforms writes each field of FrameUniforms; a spot is SPOT_WORDS words.
words = {f: n for f, _, n in struct("FrameUniforms")}
spot_words = sum(n for _, _, n in struct("Spot"))
fields, at, repeat = {"SPOT_WORDS": spot_words}, 0, None
for line in block("self.record(OP_FRAME_UNIFORMS", "self.stage = UNIFORMS;"):
    named = re.findall(r"\bu\.(\w+)", line)
    loop = re.fullmatch(r"for \w+ in (?:&u\.(\w+)|0\.\.(\d+)) \{", line)
    if loop:
        if loop.group(1):
            fields[loop.group(1).upper()] = at
        repeat = words[loop.group(1)] if loop.group(1) else int(loop.group(2))
    elif line == "}":
        repeat = None
    elif re.fullmatch(r"push_spot\(buf, \w+\);", line) and repeat:
        at += spot_words * repeat
    elif re.fullmatch(r"push_(f32|u32)\(buf, .*\);", line):
        if named:
            fields[named[0].upper()] = at
        at += repeat or 1
    elif re.fullmatch(r"push_f32s\(buf, &u\.\w+\);", line):
        fields[named[0].upper()] = at
        at += words[named[0]]
    elif line and not line.startswith(("let buf", "//")):
        sys.exit("%s: frame_uniforms has a line this script can't read: %s" % (writer_path, line))
if at != consts.get("FRAME_UNIFORM_WORDS"):
    problems.append("%s: frame_uniforms writes %d words, not FRAME_UNIFORM_WORDS" % (writer_path, at))
compare("GPU_CMD_FU_%s", {n[3:]: v for n, v in fu.items()}, fields, writer_path)

for p in problems:
    print(p)
if problems:
    sys.exit(1)
print("gpu_cmd.h agrees with engine/gpu_cmd: %d constants, %d kinds, %d vertex offsets, %d FRAME_UNIFORMS words"
      % (len(consts), len(kinds), len(asserted), len(fu)))
EOF
