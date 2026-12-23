#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests scripts/bump-rattle.sh without network, on a temp copy of the files it changes and a fake Rattle repo. Both
# scripts find their files from their own location, so only the copies can change.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/with space.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
unset RATTLE_SRC
# A git hook (scripts/ci-local.sh --install) exports GIT_DIR and friends; without this the commits below would
# land in the real repo.
while read -r var; do unset "$var"; done < <(git rev-parse --local-env-vars)

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }
says() { grep -qF -- "$1" <<< "$out" || fail "output lacks: $1"; }
bump() { "$tmp/repo/scripts/bump-rattle.sh" --rev "$rev" --sha "$sha" --log "$tmp/bootstrap.log" "$@" 2>&1; }

# refuses EXIT_CODE MESSAGE ARGS...: the bump fails with that code and message, and no file changes. Later arguments
# replace the good ones.
refuses() {
  local want="$1" message="$2" got=0
  shift 2
  rm -rf "$tmp/before"
  cp -RPp "$tmp/repo" "$tmp/before"
  out="$(bump "$@")" || got=$?
  [[ "$got" == "$want" ]] || fail "exit $got, want $want: $message"
  says "$message"
  out="$(diff -r "$tmp/before" "$tmp/repo" 2>&1)" || fail "a refused bump changed files: $message"
}

# Upstream: a commit with the new skills on main. The checkout is a clone of it, where the script looks by default.
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q "$tmp/upstream"
git -C "$tmp/upstream" config uploadpack.allowFilter true
git -C "$tmp/upstream" config uploadpack.allowAnySHA1InWant true # like GitHub, serves commits on no branch too
mkdir -p "$tmp/upstream/skills/rattle/references" "$tmp/upstream/skills/antt"
echo "new rattle skill" > "$tmp/upstream/skills/rattle/SKILL.md"
echo "new reference" > "$tmp/upstream/skills/rattle/references/new.md"
echo "new antt skill" > "$tmp/upstream/skills/antt/SKILL.md"
git -C "$tmp/upstream" add .
git -C "$tmp/upstream" commit -qm new
rev="$(git -C "$tmp/upstream" rev-parse HEAD)"
git -C "$tmp/upstream" commit -qm newer --allow-empty
git clone -q "$tmp/upstream" "$tmp/rattle"
git -C "$tmp/rattle" checkout -q "$rev"
mkdir -p "$tmp/rattle/rattle/build" # a checkout that has been bootstrapped is not clean, and need not be
echo compiler > "$tmp/rattle/rattle/build/rattle"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.file://$tmp/upstream.insteadOf" \
  GIT_CONFIG_VALUE_0=https://github.com/anthropics/rattle

mkdir -p "$tmp/repo/scripts" "$tmp/repo/toolchain" "$tmp/repo/.claude"
cp "$root/scripts/bump-rattle.sh" "$root/scripts/sync-rattle-skills.sh" "$tmp/repo/scripts/"
cp "$root/RATTLE_REV" "$tmp/repo/"
cp "$root/toolchain/pins.tsv" "$tmp/repo/toolchain/"
cp -RL "$root/.claude/skills" "$tmp/repo/.claude/" # some are links to .agents
cp -RP "$tmp/repo" "$tmp/original"

# The last lines of a real bootstrap log: the stage line, then the output of sha256sum build/rattle.
sha="$(printf 'ab%.0s' {1..32})" other="$(printf 'cd%.0s' {1..32})"
equal="Stages 4 and 5 are equal. The compiler is build/rattle, and no theorem covers it."
log() { printf '%s\n' "$@" > "$tmp/bootstrap.log"; }

# The log has to show that the bootstrap reached its fixpoint, with this compiler.
log "Stage 5" "Files build/stage4/rattle and build/stage5/rattle differ" "$sha  build/rattle"
refuses 1 "Stages 4 and 5 are equal"
log "$sha  build/rattle" "Stage 5" "$equal" "$other  build/rattle" "$sha  build/rattle"
refuses 1 "$other"
log "$equal" "$sha  build/stage1/rattle"
refuses 1 "$sha"
refuses 1 "none.log" --log "$tmp/none.log"

# From here on the log is good. This is how CI prints it, with Windows line ends and a byte that makes grep take it for
# a binary file.
log "Stage 5"$'\r' "2026-12-18T23:19:48.4Z $equal"$'\r' "2026-12-18T23:19:48.5Z $sha  build/rattle"$'\r'
printf '\0\n' >> "$tmp/bootstrap.log"

refuses 2 usage --rev "${rev:0:12}"
refuses 2 usage --rev "$(tr a-f A-F <<< "$rev")"
refuses 2 usage --sha "${sha:1}"
refuses 2 usage --log ""
refuses 2 usage --log
refuses 2 usage --force yes

# The revision has to be upstream, not just on a branch of the checkout or in a PR.
git -C "$tmp/rattle" checkout -qb local
git -C "$tmp/rattle" commit -qm local --allow-empty
refuses 1 "not on a branch or tag of" --rev "$(git -C "$tmp/rattle" rev-parse HEAD)"
git -C "$tmp/rattle" push -q origin HEAD:refs/pull/1/head
refuses 1 "not on a branch or tag of" --rev "$(git -C "$tmp/rattle" rev-parse HEAD)"
git -C "$tmp/rattle" checkout -q "$rev"
GIT_CONFIG_KEY_0="url.file://$tmp/none.insteadOf" refuses 1 "could not fetch"

# The skills have to come from that revision, unchanged.
git -C "$tmp/rattle" checkout -q origin/HEAD
refuses 1 "check out $rev"
git -C "$tmp/rattle" checkout -q "$rev"
RATTLE_SRC="$tmp/none" refuses 1 "check out $rev"
git -C "$tmp/rattle" config status.showUntrackedFiles no # a user may have this set
echo edited > "$tmp/rattle/skills/antt/notes.md"
refuses 1 "skills/antt/notes.md"
echo notes.md > "$tmp/rattle/.git/info/exclude"
refuses 1 "skills/antt/notes.md"
rm "$tmp/rattle/skills/antt/notes.md"
git -C "$tmp/upstream" rm -qr skills/antt
git -C "$tmp/upstream" commit -qm "no antt skill"
git -C "$tmp/rattle" fetch -q
git -C "$tmp/rattle" checkout -q origin/HEAD
refuses 1 "skills/antt" --rev "$(git -C "$tmp/rattle" rev-parse HEAD)"
git -C "$tmp/rattle" checkout -q "$rev"

# A pin is never replaced by another hash.
printf '%s\t%s\tsomeone\thttps://example.com/r.tar.zst\t-\trattle\tnotices/\n' "$rev" "$other" \
  >> "$tmp/repo/toolchain/pins.tsv"
refuses 1 "$other"
cp "$tmp/original/toolchain/pins.tsv" "$tmp/repo/toolchain/"

# A folder it can't write to. Root can write anywhere.
for dir in toolchain .claude/skills; do
  chmod a-w "$tmp/repo/$dir"
  [[ -w "$tmp/repo/$dir" ]] || refuses 1 "/repo/$dir"
  chmod u+w "$tmp/repo/$dir" "$tmp/before/$dir"
done

# awk's exit code for this is 2, which means wrong usage here.
rm "$tmp/repo/toolchain/pins.tsv"
refuses 1 pins.tsv
cp "$tmp/original/toolchain/pins.tsv" "$tmp/repo/toolchain/"

# These commands send signals and then do their work. git: $SIGNAL to the bump alone, while it fetches upstream. rm and
# mv: every signal to the bump and to themselves, while it cleans up, as a second Ctrl-C would, or moves its files.
mkdir "$tmp/bin"
cat > "$tmp/bin/git" <<'SH'
#!/usr/bin/env bash
PATH="${PATH#*:}"
case "${0##*/} $*" in
  "git clone "*) [[ -z "${SIGNAL:-}" ]] || { kill -s "$SIGNAL" "$PPID"; sleep 0.3; } ;;
  "rm -rf "*/.bump-rattle.?????? | "mv "*) for signal in HUP INT QUIT TERM; do kill -s "$signal" "$PPID" $$; done ;;
esac
exec "${0##*/}" "$@"
SH
chmod +x "$tmp/bin/git"
ln "$tmp/bin/git" "$tmp/bin/rm"
ln "$tmp/bin/git" "$tmp/bin/mv"
for signal in HUP INT QUIT TERM; do
  # nohup and background jobs ignore some signals. No trap can change that, so those can't interrupt a bump.
  if bash -c "trap 'exit 1' $signal; kill -s $signal \$\$"; then continue; fi
  SIGNAL="$signal" PATH="$tmp/bin:$PATH" refuses 1 ""
done
out="$(diff -r "$tmp/original" "$tmp/repo" 2>&1)" || fail "the tests above changed files"

# bumped: the three things that change, and nothing else. The row is the one from the spec.
bumped() {
  local short="${rev:0:12}" diff
  rm -rf "$tmp/want"
  cp -RP "$tmp/original" "$tmp/want"
  echo "$rev" > "$tmp/want/RATTLE_REV"
  printf '%s\t%s\tmimesis\t%s/toolchain-%s/rattle-%s-x86_64-linux.tar.zst\t-\trattle\tnotices/\n' "$rev" "$sha" \
    https://github.com/Hopline-AI/mimesis/releases/download "$short" "$short" >> "$tmp/want/toolchain/pins.tsv"
  rm -r "$tmp/want/.claude/skills/rattle" "$tmp/want/.claude/skills/antt"
  cp -R "$tmp/rattle/skills/rattle" "$tmp/rattle/skills/antt" "$tmp/want/.claude/skills/"
  diff="$(diff -r "$tmp/want" "$tmp/repo" 2>&1)" || fail "wrong files: $diff"
  for step in bootstrap.yml toolchain-release.yml PR docs/decisions/ cold-proof.yml; do says "$step"; done
}
out="$(PATH="$tmp/bin:$PATH" bump)" || fail "bump failed"
bumped
out="$(bump)" || fail "the same bump again failed"
bumped
[[ "$out" != *warning* ]] || fail "needless warning"
bump | true || fail "a bump whose output nobody reads failed"

# Someone else's row for the same compiler stays, and ours is still added: toolchain-release.yml reads only ours.
printf '%s\t%s\tsomeone\thttps://example.com/r.tar.zst\t-\trattle\tnotices/\n' "$rev" "$sha" \
  > "$tmp/repo/toolchain/pins.tsv"
out="$(bump)" || fail "bump with someone else's row failed"
out="$(cut -f 3 "$tmp/repo/toolchain/pins.tsv")"
[[ "$out" == $'someone\nmimesis' ]] || fail "wrong rows next to someone else's"

# A pins file without a final newline, a checkout in another place, and the compiler of a revision that is already
# pinned: that can be right, or the wrong log.
rm -rf "$tmp/repo"
cp -RP "$tmp/original" "$tmp/repo"
printf %s "$(cat "$tmp/original/toolchain/pins.tsv")" > "$tmp/repo/toolchain/pins.tsv"
git clone -q "$tmp/upstream" "$tmp/elsewhere"
git -C "$tmp/elsewhere" checkout -q "$rev"
git -C "$tmp/rattle" checkout -q origin/HEAD
read -r pinned sha _ < <(grep -v '^#' "$tmp/original/toolchain/pins.tsv")
log "$equal" "$sha  build/rattle"
out="$(RATTLE_SRC="$tmp/elsewhere" bump)" || fail "bump with RATTLE_SRC failed"
git -C "$tmp/rattle" checkout -q "$rev"
bumped
says "same compiler for $pinned"

echo "bump-rattle-test: ok"
