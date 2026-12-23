#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Moves mimesis to another Rattle revision. For the owner, because the files it changes are protected.
#   scripts/bump-rattle.sh --rev FULL_SHA --sha BINARY_SHA256 --log BOOTSTRAP_LOG
# Before: bootstrap that revision, keep the log, and check the revision out in RATTLE_SRC (default ../rattle). See
# "Bumping the pinned revision" in docs/BUILDING-RATTLE.md.
# Writes RATTLE_REV, adds our row to toolchain/pins.tsv, syncs .claude/skills/ and prints what is left to do.
# Everything is checked and prepared in a temp folder in the repo, so a bump that is refused or interrupted changes
# nothing. After that only a few moves are left. If one fails or the script is killed right then, run it again.
# Exit codes: 0 done; 1 refused or failed; 2 usage.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
src="${RATTLE_SRC:-$root/../rattle}"
upstream=https://github.com/anthropics/rattle
usage="usage: scripts/bump-rattle.sh --rev FULL_SHA --sha BINARY_SHA256 --log BOOTSTRAP_LOG
(40 and 64 hex digits, lower case)"

die() { echo "$2" >&2; exit "$1"; }
rev="" sha="" log="" tmp=""
trap 'rm -rf "$tmp"' EXIT
# git and awk have other codes for a failure. With a trap for signals, bash waits for the running command, which could
# still write to the temp folder. Another signal must not stop the cleanup.
trap 'trap "" HUP INT QUIT TERM; exit 1' ERR HUP INT QUIT TERM

while [[ $# -gt 0 ]]; do
  [[ $# -gt 1 ]] || die 2 "$usage"
  case "$1" in
    --rev) rev="$2" ;;
    --sha) sha="$2" ;;
    --log) log="$2" ;;
    *) die 2 "$usage" ;;
  esac
  shift 2
done
[[ "$rev" =~ ^[0-9a-f]{40}$ && "$sha" =~ ^[0-9a-f]{64}$ && -n "$log" ]] || die 2 "$usage"

# bootstrap.sh ends with this line, followed by the output of sha256sum build/rattle.
equal="Stages 4 and 5 are equal"
end="$(grep -aA1 "$equal" < "$log")" || die 1 "$log does not say \"$equal\""
grep -qF "$sha  build/rattle" <<< "$end" || die 1 "$log does not give $sha for build/rattle:
$end"

[[ -w "$root/.claude/skills" ]] || die 1 "cannot write to $root/.claude/skills"

tab=$'\t'
pins="$root/toolchain/pins.tsv"
if taken="$(grep "^$rev$tab" "$pins" | grep -v "^$rev$tab$sha$tab")"; then
  die 1 "$pins already has another compiler for $rev:
$taken"
fi
# Not refused: a revision that leaves the compiler alone may well build the same one.
other="$(awk -F "$tab" -v rev="$rev" -v sha="$sha" '$2 == sha && $1 != rev { print $1; exit }' "$pins")"
[[ -z "$other" ]] || echo "warning: $pins has the same compiler for $other. Is $log the log of $rev?" >&2

tmp="$(mktemp -d "$root/.bump-rattle.XXXXXX")" # on the same file system, so that a move is only a rename
# The sync finds its files from its own location, so this copy writes to the temp folder.
mkdir -p "$tmp/scripts" "$tmp/.claude/skills"
echo "$rev" > "$tmp/RATTLE_REV"
cp "$root/scripts/sync-rattle-skills.sh" "$tmp/scripts/"
RATTLE_SRC="$src" bash "$tmp/scripts/sync-rattle-skills.sh" > /dev/null ||
  die 1 "cannot sync the skills: check out $rev in $src, or set RATTLE_SRC"
edited="$(git -C "$src" status --porcelain --untracked-files=all --ignored -- skills)"
[[ -z "$edited" ]] || die 1 "the skills in $src are not the ones from $rev:
$edited"
awk 1 "$pins" > "$tmp/pins.tsv" # ends the last line if it has no newline
if ! grep -q "^$rev$tab$sha${tab}mimesis$tab" "$pins"; then
  release="https://github.com/Hopline-AI/mimesis/releases/download/toolchain-${rev:0:12}"
  printf '%s\t%s\tmimesis\t%s/rattle-%s-x86_64-linux.tar.zst\t-\trattle\tnotices/\n' \
    "$rev" "$sha" "$release" "${rev:0:12}" >> "$tmp/pins.tsv"
fi

# Downloads the commits only, no files. On a branch or tag: a commit of a fork or an unmerged PR does not count.
git clone -q --bare --filter=tree:0 "$upstream" "$tmp/upstream" || die 1 "could not fetch $upstream"
[[ -n "$(git -C "$tmp/upstream" for-each-ref --contains "$rev" 2> /dev/null)" ]] ||
  die 1 "$rev is not on a branch or tag of $upstream"

trap '' HUP INT QUIT TERM # a signal now would leave it half done
mv -f "$tmp/pins.tsv" "$pins" # first, because it fails if toolchain/ is read-only
rm -rf "$root/.claude/skills/rattle" "$root/.claude/skills/antt"
mv "$tmp/.claude/skills/rattle" "$tmp/.claude/skills/antt" "$root/.claude/skills/"
mv -f "$tmp/RATTLE_REV" "$root/RATTLE_REV"

# The bump is done, even if nobody reads this.
cat <<DONE || true
RATTLE_REV is now $rev, with compiler $sha. Nothing is committed yet. Left to do:
  1. Push a branch with these changes and run bootstrap.yml on it, then toolchain-release.yml with that run's ID.
  2. Open the PR.
  3. Add an ADR for the bump in docs/decisions/.
  4. Run cold-proof.yml on the PR branch.
DONE
