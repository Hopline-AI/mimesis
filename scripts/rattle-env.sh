#!/usr/bin/env bash
# Finds the Rattle checkout and compiler. Prints them, exits 1 with a hint if missing.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# In a git hook GIT_DIR points at this repo, and git -C would ask it instead of the Rattle checkout.
while read -r var; do unset "$var"; done < <(git rev-parse --local-env-vars 2>/dev/null)
src="${RATTLE_SRC:-$root/../rattle}"
bin="$src/rattle/build/rattle"
want="$(cat "$root/RATTLE_REV")"
[[ -e "$src/.git" ]] || { echo "no rattle checkout at $src (set RATTLE_SRC)" >&2; exit 1; }
have="$(git -C "$src" rev-parse HEAD)"
[[ "$have" == "$want" ]] || { echo "rattle checkout at $have, RATTLE_REV pins $want" >&2; exit 1; }
[[ -x "$bin" ]] || { echo "no compiler at $bin: see docs/BUILDING-RATTLE.md" >&2; exit 1; }
command -v bazel >/dev/null || { echo "bazel (bazelisk) not on PATH" >&2; exit 1; }
echo "RATTLE_SRC=$src"
echo "RATTLE_BIN=$bin"
