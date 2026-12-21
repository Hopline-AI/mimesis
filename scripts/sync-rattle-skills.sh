#!/usr/bin/env bash
# Re-copy the Rattle and AnTT skills from a Rattle checkout at the pinned commit.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
rattle="${RATTLE_SRC:-$root/../rattle}"
rev="$(cat "$root/RATTLE_REV")"
have="$(git -C "$rattle" rev-parse HEAD)"
[[ "$have" == "$rev" ]] || { echo "rattle checkout is at $have, RATTLE_REV pins $rev" >&2; exit 1; }
for s in rattle antt; do
  rm -rf "$root/.claude/skills/$s"
  cp -r "$rattle/skills/$s" "$root/.claude/skills/$s"
done
echo "synced skills from rattle@$rev"
