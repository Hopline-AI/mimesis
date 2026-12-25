#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests scripts/unverified-lines.sh on a throwaway tree with a known count in every field: blank lines, line and
# block comments, comments that start or end mid-line, comment markers inside strings, extern blocks, guard lines,
# and the files that must not count.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
t="$tmp/repo"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
put() { mkdir -p "$(dirname "$t/$1")"; cat > "$t/$1"; }

mkdir -p "$t/scripts"
cp "$root/scripts/unverified-lines.sh" "$t/scripts/"

# No platform/ and no Rattle: every field is 0.
[[ "$("$t/scripts/unverified-lines.sh" --json)" == \
  '{"schema":"mimesis-unverified/1","c":0,"shaders":0,"rattle_ffi":0,"guards":0,"native_total":0,"web":0}' ]] ||
  fail "an empty tree does not count 0"

# 9 code lines: #include, int f, return, }, const char, int z, int g, int h, int k.
put platform/a.c <<'C'
/* licence
 * block */
#include "a.h"

int f(void) { // trailing
  return 1; /* inline */
}
  // indented comment
/* one-line block */
const char *s = "/* not a comment // either";
int z;
/* start */ int g;
int h; /* opens
   still a comment

*/ int k;
C
# 1, and no newline at the end.
printf '// header\n\nint f(void);' | put platform/tests/a.h
# 2: GLSL in platform/shaders/*, but not in a folder under it.
put platform/shaders/post.frag <<'GLSL'
#version 450
// comment
void main() {}
GLSL
put platform/shaders/old/x.frag <<<'void unused() {}'
# Web: 2 lines of JavaScript, 1 of C; none of it native.
put platform/web/host.mjs <<'JS'
// host
const url = "http://example";

/* b */
export { url };
JS
put platform/web/stub.c <<<'int w;'
# 3 lines inside the extern block; the lines outside it and its own braces don't count. A lifetime's ' opens no
# string, so the block comment after it is one.
put engine/platform_ffi/src/lib.rt <<'RT'
// ffi
use std::vec::Vec;
unsafe extern "C" {
    // a comment inside
    safe fn plat_now() -> u64;

    safe fn plat_poll(out: &mut [u8]) -> i32 ensures { true };
    safe fn plat_get(x: &'static u8) -> u8; /* starts a comment
       that ends here */
}
pub fn now<'a>(x: &'a u64) -> u64 { *x }
RT
# 2 guard lines in Rattle; one in third_party and one in a C file don't count.
put engine/x/src/lib.rt <<'RT'
let a = f(); // guard: reason until 2027-01-01
// not one
let b = g(); // guard: another until 2027-02-01
RT
put third_party/up__stream/src/lib.rt <<<'let c = h(); // guard: upstream'
put engine/x/src/note.txt <<<'guard: not Rattle'

want='{"schema":"mimesis-unverified/1","c":10,"shaders":2,"rattle_ffi":3,"guards":2,"native_total":17,"web":3}'
got="$("$t/scripts/unverified-lines.sh" --json)"
[[ "$got" == "$want" ]] || fail "counts: got $got, want $want"
python3 -m json.tool <<< "$got" > /dev/null || fail "not JSON: $got"

got="$("$t/scripts/unverified-lines.sh")"
[[ "$got" == $'c 10\nshaders 2\nrattle_ffi 3\nguards 2\nnative_total 17\nweb 3' ]] || fail "plain output: $got"

if "$t/scripts/unverified-lines.sh" --yaml 2> /dev/null; then fail "an unknown option passes"; fi
echo "unverified-lines-test: ok"
