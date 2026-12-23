#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# No iteration order in the simulation may come from a hash seed (specs/0002-architecture.md, "Object model"). This
# fails on HashMap, HashSet or RandomState in the Rattle sources of the simulation crates, outside // comments.
set -euo pipefail
cd "$(dirname "$0")/.."
dirs=()
for d in engine/ecs engine/world engine/components engine/sim engine/app engine/scene games/*/src; do
  if [[ -d "$d" ]]; then dirs+=("$d"); fi
done
[[ ${#dirs[@]} -gt 0 ]] || exit 0
if ! find "${dirs[@]}" -name '*.rt' -exec awk '
    { code = $0; sub(/\/\/.*/, "", code) }
    code ~ /HashMap|HashSet|RandomState/ { print FILENAME ":" FNR ": " $0; bad = 1 }
    END { exit bad }' {} +; then
  echo "a hashed collection in a simulation crate makes iteration order depend on a hash seed:" \
    "use SparseSet, a sorted Vec or BTreeMap"
  exit 1
fi
