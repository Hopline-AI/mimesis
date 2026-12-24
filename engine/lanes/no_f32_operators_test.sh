#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# engine/lanes keeps the rule of specs/0004-math.md: no plain f32 operator anywhere in the crate, since lane
# operators carry no NaN goals and scalar ones do. With comments taken out, this fails on
#   - a line that names the scalar type f32 (not f32x4 or f32x8) or holds a float literal, and also an arithmetic or
#     comparison operator;
#   - an operator next to a name that the same file binds with type f32.
# It can't see types, so it is a tripwire, not a proof; the proofs refuse what it misses (NaN goals stay open).
set -euo pipefail
cd "${1:-engine/lanes}"
op='( [-+*/<>] | [<>=!]= |[-+*/]= )'
found=0 files=0
for f in src/*.rt; do
  files=$((files + 1))
  code=$(sed 's://.*$::' "$f")
  hits=$(grep -nE "(\bf32\b[^x]|\bf32$|[0-9]\.[0-9])" <<< "$code" | grep -E "$op" || true)
  while read -r name; do
    [[ -n $name ]] && hits+=$'\n'$(grep -nE "\b$name\b *$op|$op *\b$name\b" <<< "$code" || true)
  done < <(grep -oE '\b[a-z_][a-z0-9_]*: f32\b' <<< "$code" | cut -d: -f1 | sort -u)
  hits=$(grep -v '^$' <<< "$hits" || true)
  if [[ -n $hits ]]; then echo "$f: plain f32 operator:"; echo "$hits"; found=1; fi
done
[[ $files -gt 0 ]] || { echo "no sources found"; exit 1; }
exit $found
