#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Counts the unverified surface (specs/0008-platform.md, "Unverified line count"): non-blank, non-comment lines in
# platform/**/*.{c,h}, platform/shaders/*, the extern blocks of engine/platform_ffi, and Rattle lines carrying
# `guard:`; platform/web/** is counted on its own. A line is a comment if all it holds is // or /* */ comment text,
# the comment syntax of C, GLSL, WGSL, JavaScript and Rattle alike.
#   unverified-lines.sh          one "field count" line each
#   unverified-lines.sh --json   {"schema":"mimesis-unverified/1","c":N,...,"native_total":N,"web":N}
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  "" | --json) ;;
  *) echo "usage: unverified-lines.sh [--json]" >&2; exit 2 ;;
esac
python3 - "${1:-}" <<'PY'
import json
import sys
from pathlib import Path


def code_lines(text, quotes="\"'`"):
    """For each line of text, whether it holds anything outside comments. A string counts as code, and so does
    anything after an unclosed quote on its line."""
    lines, has_code, block, quote = [], False, False, None
    i = 0
    while i < len(text):
        ch, nxt = text[i], text[i + 1 : i + 2]
        if ch == "\n":
            lines.append(has_code)
            has_code = False
            # A string never spans lines here; a line comment ends with its line.
            quote = None
        elif block:
            if ch == "*" and nxt == "/":
                block = False
                i += 1
        elif quote:
            has_code = True
            if ch == "\\":
                i += 1
            elif ch == quote:
                quote = None
        elif ch == "/" and nxt == "/":
            end = text.find("\n", i)
            i = len(text) if end < 0 else end
            continue
        elif ch == "/" and nxt == "*":
            block = True
            i += 1
        elif not ch.isspace():
            has_code = True
            if ch in quotes:
                quote = ch
        i += 1
    if text and not text.endswith("\n"):
        lines.append(has_code)
    return lines


def read(path):
    return path.read_text(errors="replace")


def count(paths):
    return sum(sum(code_lines(read(p))) for p in paths)


def files(pattern, base="platform"):
    root = Path(base)
    return sorted(p for p in root.glob(pattern) if p.is_file()) if root.is_dir() else []


def extern_blocks(path):
    """The code lines inside the `unsafe extern "C" { ... }` blocks of a Rattle file, its braces' lines excluded.
    Lifetimes make ' no quote in Rattle."""
    text = read(path)
    n, inside, depth = 0, False, 0
    for line, code in zip(text.split("\n"), code_lines(text, "\"")):
        bare = line.split("//")[0]
        if not inside:
            if bare.lstrip().startswith(("extern", "unsafe extern")) and "{" in bare:
                inside, depth = True, bare.count("{") - bare.count("}")
            continue
        depth += bare.count("{") - bare.count("}")
        if depth <= 0:
            inside = False
        elif code:
            n += 1
    return n


native = [p for p in files("**/*.c") + files("**/*.h") if "web" not in p.relative_to("platform").parts[:1]]
shaders = files("shaders/*")
ffi = files("**/*.rt", "engine/platform_ffi")
skip = {".git", "third_party", "bazel-bin", "bazel-out", "bazel-testlogs"}
rattle = sorted(p for p in Path(".").rglob("*.rt") if not skip & set(p.parts) and not p.parts[0].startswith("bazel-"))
counts = {
    "schema": "mimesis-unverified/1",
    "c": count(native),
    "shaders": count(shaders),
    "rattle_ffi": sum(extern_blocks(p) for p in ffi),
    "guards": sum("guard:" in line for p in rattle for line in read(p).split("\n")),
}
counts["native_total"] = counts["c"] + counts["shaders"] + counts["rattle_ffi"] + counts["guards"]
counts["web"] = count(files("web/**/*"))
if sys.argv[1] == "--json":
    print(json.dumps(counts, separators=(",", ":")))
else:
    for k, v in counts.items():
        if k != "schema":
            print(k, v)
PY
