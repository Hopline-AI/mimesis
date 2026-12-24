#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Each tests/bad/SCHnnn-*.txt must fail with SCHnnn and no other code: exit 2, or exit 1 for SCH011 (generated files
# out of date). A file named *-list.txt is the schema list itself. Every code that src/ can emit needs a fixture.
# Then the schema hash: tests/hash/spaced.txt (base.txt with comments, blank lines, runs of spaces and a CRLF) must
# generate the same files as base.txt, and changed.txt (one default changed) a different hash.
set -uo pipefail
here=$PWD/tools/schemagen
gen=$here/schemagen
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0
fail() { echo "FAIL: $*"; failed=$((failed + 1)); }

# A root holding one schema file, listed as s.txt, and empty output folders.
root_with() {
  local root=$work/$2
  mkdir -p "$root/engine/components/src/generated" "$root/engine/components/specs" "$root/engine/components/proofs" \
    "$root/engine/schema/gen" "$root/engine/world/src/generated"
  if [[ $1 == *-list.txt ]]; then cp "$1" "$root/schema.list"; else cp "$1" "$root/s.txt"; echo s.txt > "$root/schema.list"; fi
  echo "$root"
}

ran=0
for fixture in "$here"/tests/bad/SCH*.txt; do
  name=${fixture##*/}
  want=${name%%-*}
  status=2; [[ $want == SCH011 ]] && status=1
  root=$(root_with "$fixture" "bad-$name")
  out=$("$gen" --root "$root" --list schema.list --check); got=$?
  codes=$(grep -o '"code":"[A-Z]*[0-9]*"' <<< "$out" | sort -u | tr '\n' ' ')
  [[ $got == "$status" ]] || fail "$name: exit $got, want $status; $out"
  [[ $codes == "\"code\":\"$want\" " ]] || fail "$name: codes $codes, want only $want"
  ran=$((ran + 1))
done

for code in $(grep -oh 'b"SCH[0-9]*"' "$here"/src/*.rt | grep -o 'SCH[0-9]*' | sort -u); do
  compgen -G "$here/tests/bad/$code-*.txt" > /dev/null || fail "$code has no fixture in tests/bad"
done

for name in base spaced changed; do
  root=$(root_with "$here/tests/hash/$name.txt" "hash-$name")
  "$gen" --root "$root" --list schema.list 2> /dev/null || fail "$name.txt: exit $?, want 0"
  "$gen" --root "$root" --list schema.list --check > /dev/null || fail "$name.txt: not current right after writing"
done
types=engine/components/src/generated/types.rt specs=engine/components/specs/Gen.antt
for f in $types $specs engine/schema/gen/components.schema.json engine/world/src/generated/world.rt \
  engine/components/src/generated/text.rt engine/world/src/generated/scene_io.rt \
  engine/components/src/generated/binary.rt engine/components/src/generated/binary_tests.rt \
  engine/components/proofs/Gen.antt; do
  cmp -s "$work/hash-base/$f" "$work/hash-spaced/$f" || fail "spaced.txt gives another $f than base.txt"
done
hash() { grep -m1 'Schema hash' "$work/hash-$1/$types"; }
[[ -n $(hash base) && $(hash base) != "$(hash changed)" ]] || fail "changed.txt has base.txt's hash: $(hash base)"

# The bad fixtures' count guards against a glob that matched nothing.
echo "$ran bad schemas, $failed failures"
[[ $failed == 0 && $ran -ge 36 ]]
