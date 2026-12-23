#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests scripts/check-sim-collections.sh on throwaway repo trees: a hashed collection in any simulation crate fails
# with its file and line, and one in a comment or outside the simulation crates passes.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }
says() { grep -qF -- "$1" <<< "$out" || fail "output lacks: $1"; }

# tree FILE LINE: a fresh repo with the lint and a clean crate, plus FILE holding LINE as its second line
tree() {
  rm -rf "$tmp/repo"
  mkdir -p "$tmp/repo/scripts" "$tmp/repo/engine/ecs/src" "$tmp/repo/$(dirname "$1")"
  cp "$root/scripts/check-sim-collections.sh" "$tmp/repo/scripts/"
  printf '// clean\npub fn f() -> u32 { 1 }\n' > "$tmp/repo/engine/ecs/src/lib.rt"
  printf '// planted\n%s\n' "$2" > "$tmp/repo/$1"
}
passes() { out="$("$tmp/repo/scripts/check-sim-collections.sh" 2>&1)" || fail "failed on $1"; }
fails() {
  if out="$("$tmp/repo/scripts/check-sim-collections.sh" 2>&1)"; then fail "passed on $1"; fi
  says "$1:2: "
  says "use SparseSet, a sorted Vec or BTreeMap"
}

for crate in ecs world components sim app scene; do
  tree "engine/$crate/src/lib.rt" "let m: HashMap<u32, u32> = HashMap::new();"
  fails "engine/$crate/src/lib.rt"
done
tree games/demo/src/main.rt "let m: HashMap<u32, u32> = HashMap::new();"
fails games/demo/src/main.rt
tree engine/sim/specs/world.rt "fn ids(s: HashSet<u32>) {}"
fails engine/sim/specs/world.rt
tree engine/sim/src/seed.rt "let s = RandomState::new(); // a seed"
fails engine/sim/src/seed.rt

tree engine/sim/src/lib.rt "pub fn f() {} // not a HashMap, see BTreeMap"
passes "a HashMap in a comment"
tree engine/sim/src/lib.rt "/// Unlike a HashSet, this iterates in insertion order."
passes "a HashSet in a doc comment"
tree tools/mcp/src/main.rt "let m: HashMap<u32, u32> = HashMap::new();"
passes "a HashMap under tools/"
tree engine/sim/README.md "Never use a HashMap here."
passes "a HashMap in a file that is not Rattle"
rm -r "$tmp/repo/engine"
passes "a repo without simulation crates"

echo "check-sim-collections-test: ok"
