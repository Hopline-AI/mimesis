#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests scripts/fetch-toolchain.sh without network: the archives are file:// fixtures, and the script runs from
# a throwaway repo root, so even its default destination (../rattle) stays inside the temp dir.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
command -v zstd >/dev/null || { echo "this test needs zstd (apt install zstd, brew install zstd)" >&2; exit 1; }
tmp="$(mktemp -d "${TMPDIR:-/tmp}/with space.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export TMPDIR="$tmp" # the run that gets killed below can't clean up its own temp dir
unset RATTLE_SRC
# A git hook (scripts/ci-local.sh --install) exports GIT_DIR and friends; without this the commits below would
# land in the real repo.
while read -r var; do unset "$var"; done < <(git rev-parse --local-env-vars)

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }

# run EXIT_CODE ARGS...: runs the script, checks its exit code and that it cleans up, leaves its output in $out
run() {
  local want="$1" got=0
  shift
  : > "$tmp/curl.log"
  out="$(TMPDIR="$tmp/tmpdir" "$tmp/repo/scripts/fetch-toolchain.sh" "$@" 2>&1)" || got=$?
  [[ "$got" == "$want" ]] || fail "exit $got, want $want: fetch-toolchain.sh $*"
  ! compgen -G "$tmp/tmpdir/*" > /dev/null || fail "temporary files left behind: fetch-toolchain.sh $*"
}
says() { grep -qF -- "$1" <<< "$out" || fail "output lacks: $1"; }
downloads() { [[ "$(wc -l < "$tmp/curl.log" | tr -d ' ')" == "$1" ]] || fail "want $1 downloads"; }
# installed DIR [NOTICES]: DIR holds the good compiler, its notices and nothing else
installed() {
  if ! cmp -s "$tmp/good/rattle" "$1/rattle" || [[ ! -x "$1/rattle" ]]; then fail "good compiler not installed in $1"; fi
  [[ "$(cd "$1" && find . | sort | tr '\n' ' ')" == ". ./rattle ./rattle-notices ${2:-./rattle-notices/LICENSE} " ]] ||
    fail "wrong files in $1"
}
sources() {
  [[ "$(git -C "$1" rev-parse HEAD)" == "$rev" ]] || fail "sources in $1 not at the pinned commit"
  [[ "$(cat "$1/rattle/MODULE.bazel")" == pinned ]] || fail "sources in $1 not checked out"
}
sha() { sha256sum < "$1" | cut -d' ' -f1; }

# Upstream stand-in: the pinned commit, then a newer one on the default branch. Like on GitHub, the clone leaves the
# file contents to the checkout (allowFilter).
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q "$tmp/upstream"
git -C "$tmp/upstream" config uploadpack.allowFilter true
mkdir "$tmp/upstream/rattle"
echo pinned > "$tmp/upstream/rattle/MODULE.bazel"
echo /build > "$tmp/upstream/rattle/.gitignore"
echo readme > "$tmp/upstream/README.md"
git -C "$tmp/upstream" add .
git -C "$tmp/upstream" commit -qm pinned
rev="$(git -C "$tmp/upstream" rev-parse HEAD)"
git -C "$tmp/upstream" commit -qm newer --allow-empty
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.file://$tmp/upstream.insteadOf" \
  GIT_CONFIG_VALUE_0=https://github.com/anthropics/rattle

mkdir -p "$tmp/repo/scripts" "$tmp/bin" "$tmp/tmpdir"
cp "$root/scripts/fetch-toolchain.sh" "$root/scripts/rattle-env.sh" "$tmp/repo/scripts/"
echo "$rev" > "$tmp/repo/RATTLE_REV"
export MIMESIS_TOOLCHAIN_PINS="$tmp/pins.tsv"

# curl logs every download, so they can be counted. With CURL_814=1 it has the bug of curl 8.14: a failed download
# exits 0 when --retry is on. The real curl never retries, so its own version makes no difference.
cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == --version ]]; then
  if [[ -n "${CURL_814:-}" ]]; then echo "curl 8.14.1 (test)"; else echo "curl 8.5.0 (test)"; fi
  exit
fi
echo "$*" >> "$LOGS/curl.log"
"$REAL_CURL" "$@" --retry 0 || got=$?
if [[ -n "${CURL_814:-}" && "$*" == *"--retry 3"* ]]; then exit 0; fi
exit "${got:-0}"
EOF
# With MEET="A B", git A waits until a second git A has started (10 s at most), and git B for a second git B.
cat > "$tmp/bin/git" <<'EOF'
#!/usr/bin/env bash
for command in ${MEET:-}; do
  [[ " $* " == *" $command "* ]] || continue
  echo x >> "$LOGS/$command.log"
  for _ in {1..500}; do [[ "$(wc -l < "$LOGS/$command.log")" -lt 2 ]] || break; sleep 0.02; done
done
exec "$REAL_GIT" "$@"
EOF
# cp fails when its options match the pattern in NO_CP.
cat > "$tmp/bin/cp" <<'EOF'
#!/usr/bin/env bash
[[ -z "${NO_CP:-}" || "$1" != $NO_CP ]] || exit 1
exec "$REAL_CP" "$@"
EOF
echo '#!/bin/sh' > "$tmp/bin/bazel" # rattle-env.sh wants one on PATH
chmod +x "$tmp/bin/"*
REAL_CURL="$(command -v curl)" REAL_GIT="$(command -v git)" REAL_CP="$(command -v cp)"
export REAL_CURL REAL_GIT REAL_CP LOGS="$tmp" PATH="$tmp/bin:$PATH"

for kind in good bad; do
  mkdir -p "$tmp/$kind/notices" "$tmp/$kind/proof-cache"
  echo "$kind compiler" > "$tmp/$kind/rattle"
  echo licence > "$tmp/$kind/notices/LICENSE"
  echo stale > "$tmp/$kind/proof-cache/result"
  chmod a-w "$tmp/$kind/notices" # once extracted, such a directory can't simply be deleted
  tar --zstd -cf "$tmp/$kind.tar.zst" -C "$tmp/$kind" rattle notices proof-cache
  chmod u+w "$tmp/$kind/notices"
done
mkdir -p "$tmp/dir/rattle" "$tmp/dir/notices"
tar --zstd -cf "$tmp/dir.tar.zst" -C "$tmp/dir" rattle notices
tar --zstd -cf "$tmp/bare.tar.zst" -C "$tmp/good" rattle
mkdir "$tmp/sub" "$tmp/urandom" "$tmp/zero"
cp "$tmp/good/rattle" "$tmp/good/notices/LICENSE" "$tmp/sub"
echo notice > "$tmp/sub/NOTICE"
tar --zstd -cf "$tmp/sub.tar.zst" -C "$tmp" sub
for kind in urandom zero; do # a big archive, and a small one with a big file in it
  head -c 300000 "/dev/$kind" > "$tmp/$kind/rattle"
  tar --zstd -cf "$tmp/$kind.tar.zst" -C "$tmp/$kind" rattle
done
good_sha="$(sha "$tmp/good/rattle")"
bad_sha="$(sha "$tmp/bad/rattle")"

# row SOURCE ARCHIVE [ARCHIVE_SHA256 [MEMBER NOTICES]]
row() {
  printf '%s\t%s\t%s\tfile://%s\t%s\t%s\t%s\n' \
    "$rev" "$good_sha" "$1" "${tmp// /%20}/$2" "${3:--}" "${4:-rattle}" "${5:-notices/}"
}

# Good source: installs exactly the compiler and its notices. Rows for another revision are skipped.
{ echo "# comment"; rev=0 row other bad.tar.zst; row one good.tar.zst "$(sha "$tmp/good.tar.zst")"; } > "$tmp/pins.tsv"
run 0 --dest "$tmp/a"
downloads 1
installed "$tmp/a"
[[ "$(tail -n 1 <<< "$out")" == "installed rattle $good_sha from one -> $tmp/a/rattle" ]] || fail "wrong last line"

# Rerun: ok without a download, unless forced or the compiler there is another one.
run 0 --dest "$tmp/a"
[[ "$out" == "ok $tmp/a/rattle" ]] || fail "rerun did not print ok"
downloads 0
run 0 --dest "$tmp/a" --force
downloads 1
echo "another compiler" > "$tmp/a/rattle"
run 0 --dest "$tmp/a"
downloads 1
installed "$tmp/a"

# Wrong binary, or an archive that doesn't match its pin: exit 3, both hashes printed, nothing installed.
row one bad.tar.zst > "$tmp/pins.tsv"
run 3 --dest "$tmp/b"
says "one"; says "$good_sha"; says "$bad_sha"
[[ ! -e "$tmp/b" ]] || fail "installed something from a bad source"
row one good.tar.zst "$bad_sha" > "$tmp/pins.tsv"
run 3 --dest "$tmp/b"
[[ ! -e "$tmp/b" ]] || fail "installed something from a bad archive"

# Unreachable, a wrong archive, a directory for a compiler, no notices, bad, good: falls through to the last row, which
# has no newline here, and like cs21b043 a subdirectory and two notices. --source picks one row.
{
  row gone none.tar.zst; row changed good.tar.zst "$bad_sha"; row dir dir.tar.zst; row bare bare.tar.zst
  row bad bad.tar.zst
} > "$tmp/pins.tsv"
printf %s "$(row good sub.tar.zst - sub/rattle sub/LICENSE,sub/NOTICE)" >> "$tmp/pins.tsv"
run 0 --dest "$tmp/b"
installed "$tmp/b" "./rattle-notices/LICENSE ./rattle-notices/NOTICE"
says "from good ->"
downloads 6
# A 404 page is no archive (-f), GitHub redirects its downloads (-L), and a source that stalls doesn't block the next.
grep -q -- "^-fsSL --retry 3 --connect-timeout .* --speed-time" "$tmp/curl.log" || fail "curl lacks an option"
run 4 --dest "$tmp/c" --source gone
CURL_814=1 run 4 --dest "$tmp/c" --source gone
run 3 --dest "$tmp/c" --source bad
run 2 --dest "$tmp/c" --source typo
{ row bad bad.tar.zst; row gone none.tar.zst; } > "$tmp/pins.tsv"
run 3 --dest "$tmp/c"

# Usage and environment problems: exit 2 before any download.
run 2 --dest
run 2 --dest --force
run 2 --nonsense
run 2 --dest "$tmp/pins.tsv/c"
says "cannot write to $tmp/pins.tsv"
downloads 0
MIMESIS_TOOLCHAIN_PINS="$tmp/none.tsv" run 2 --dest "$tmp/c"
says "cannot read $tmp/none.tsv"
row one good.tar.zst | cut -f 1-6 > "$tmp/pins.tsv"
run 2 --dest "$tmp/c"
says "the row for one lacks a column"
row one good.tar.zst > "$tmp/pins.tsv"
mkdir "$tmp/few"
for tool in bash cat cut dirname mktemp rm sha256sum curl tar zstd; do
  ln -s "$(command -v "$tool")" "$tmp/few/$tool"
done
for tool in sha256sum curl tar zstd; do
  mv "$tmp/few/$tool" "$tmp/hidden"
  PATH="$tmp/few" run 2 --dest "$tmp/c"
  says "$tool is not installed"
  downloads 0
  mv "$tmp/hidden" "$tmp/few/$tool"
done
RATTLE_SRC="$tmp/pins.tsv/c" run 2 --with-source
rmdir "$tmp/tmpdir"
run 2 --dest "$tmp/c"
mkdir "$tmp/tmpdir"

# A full disk is a local problem too, whether the download or the extraction hits it. Here it is a limit of 32 KiB on
# the size of files.
for kind in urandom zero; do
  row one "$kind.tar.zst" - rattle rattle > "$tmp/pins.tsv"
  (trap '' XFSZ; ulimit -f 32; run 2 --dest "$tmp/c"; says "cannot write to $tmp/tmpdir")
done
[[ ! -e "$tmp/c" ]] || fail "a failed run installed something"

# Default destination, then the sources around it: the clone lands on the pinned commit and keeps the compiler.
# Git's fsmonitor stays off: on macOS its daemon would make the script hang.
row one good.tar.zst > "$tmp/pins.tsv"
run 0
installed "$tmp/rattle/rattle/build"
# shellcheck disable=SC2016 # git runs this value in a shell
GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_1=core.fsmonitor GIT_CONFIG_VALUE_1='echo x >> "$LOGS/fsmonitor.log"; :' \
  run 0 --with-source
[[ ! -e "$tmp/fsmonitor.log" ]] || fail "git used fsmonitor"
[[ "$out" == "ok "* && "$out" != *$'\n'* ]] || fail "did not just print ok"
downloads 0
installed "$tmp/rattle/rattle/build"
sources "$tmp/rattle"
run 2 --dest "$tmp/rattle" # DIR/rattle is a source directory there, not a place for the compiler

# A checkout at another commit is reported, never moved.
git -C "$tmp/rattle" checkout -q origin/HEAD
other="$(git -C "$tmp/rattle" rev-parse HEAD)"
run 2 --with-source
says "rattle checkout at $other, RATTLE_REV pins $rev"
[[ "$(git -C "$tmp/rattle" rev-parse HEAD)" == "$other" ]] || fail "moved an existing checkout"

# Killed during the checkout, the slow part on the real repo: the next run still ends with all sources in place.
set -m # a process group of its own, so the kill gets git too, like Ctrl-C or a cancelled CI job
MEET=checkout RATTLE_SRC="$tmp/killed" "$tmp/repo/scripts/fetch-toolchain.sh" --with-source > /dev/null 2>&1 &
set +m
while [[ ! -s "$tmp/checkout.log" ]] && kill -0 "$!"; do sleep 0.1; done
kill -KILL -- "-$!"
wait "$!" 2>/dev/null || true
RATTLE_SRC="$tmp/killed" run 0 --with-source
sources "$tmp/killed"
says "$tmp/killed/.clone."

# SIGTERM for the whole process group just before the script deletes its staged clone, and an rm that fails after that:
# the script still cleans up and keeps its exit code.
set -m
(
  # shellcheck disable=SC2317,SC2329 # the script calls it
  rm() {
    [[ "$*" == */.clone.* ]] || { command rm "$@"; return; }
    unset -f rm
    kill -TERM 0
    command rm "$@"
    return 1
  }
  export -f rm
  RATTLE_SRC="$tmp/stopped" exec "$tmp/repo/scripts/fetch-toolchain.sh" --with-source
) > /dev/null 2>&1 &
set +m
wait "$!" 2>/dev/null || fail "the cleanup changed the exit code"
! compgen -G "$tmp/stopped/.clone.*" > /dev/null || fail "staged clone left behind"
sources "$tmp/stopped"

# Two runs at once, neither of which found a checkout: both succeed, and there is one clean checkout.
: > "$tmp/checkout.log"
pids=()
for i in 0 1; do
  MEET="checkout diff" RATTLE_SRC="$tmp/shared" "$tmp/repo/scripts/fetch-toolchain.sh" --with-source > "$tmp/run$i.log" 2>&1 &
  pids+=("$!")
done
for i in 0 1; do wait "${pids[i]}" || { out="$(cat "$tmp/run$i.log")"; fail "parallel run $i failed"; }; done
sources "$tmp/shared"
installed "$tmp/shared/rattle/build"
[[ -z "$(git -C "$tmp/shared" status --porcelain)" ]] || fail "parallel runs left files behind"
[[ ! -e "$tmp/shared/.git/.git" ]] || fail "the slower run put its .git into the other one"

# Files without a .git: those from the pinned commit are fine (a killed run can leave them), others stop the script.
mkdir -p "$tmp/left/rattle" "$tmp/theirs/rattle"
echo pinned > "$tmp/left/rattle/MODULE.bazel"
RATTLE_SRC="$tmp/left" run 0 --with-source
sources "$tmp/left"
echo changed > "$tmp/theirs/rattle/MODULE.bazel"
RATTLE_SRC="$tmp/theirs" run 2 --with-source
says "rattle/MODULE.bazel"
[[ "$(cd "$tmp/theirs" && find . -type f -exec cat {} +)" == changed ]] || fail "touched somebody else's files"
# Neither are a file where Rattle has a directory (here a compiler, installed with --dest) and the reverse.
mkdir -p "$tmp/clash/README.md"
echo mine > "$tmp/clash/rattle"
RATTLE_SRC="$tmp/clash" run 2 --with-source
[[ "$(tail -n 2 <<< "$out" | tr '\n' ' ')" == "README.md/ rattle " ]] || fail "did not list what is in the way"
[[ "$(cd "$tmp/clash" && find . | LC_ALL=C sort | tr '\n' ' ')" == ". ./README.md ./rattle " ]] ||
  fail "touched somebody else's directory"

# Files that can't be put in place, as on a full disk: no .git without them, so the next run starts over. That one has
# a file system without hard links.
NO_CP="-RP*" RATTLE_SRC="$tmp/copied" run 2 --with-source
says "could not put the Rattle sources into $tmp/copied"
[[ ! -e "$tmp/copied/.git" ]] || fail "a .git without its files"
NO_CP="-*l*" RATTLE_SRC="$tmp/copied" run 0 --with-source
sources "$tmp/copied"

# A checkout whose .git is a file, like a git worktree, is fine here and for rattle-env.sh.
mv "$tmp/copied/.git" "$tmp/copied.git"
echo "gitdir: $tmp/copied.git" > "$tmp/copied/.git"
RATTLE_SRC="$tmp/copied" run 0 --with-source
out="$(RATTLE_SRC="$tmp/copied" "$tmp/repo/scripts/rattle-env.sh" 2>&1)" || fail "rattle-env.sh rejects a .git file"
# In a git hook, GIT_DIR names the repo that is being pushed.
git init -q "$tmp/pushed"
out="$(GIT_DIR="$tmp/pushed/.git" RATTLE_SRC="$tmp/copied" "$tmp/repo/scripts/rattle-env.sh" 2>&1)" || fail "rattle-env.sh asks the repo in GIT_DIR"

# With the sources in place, DIR/rattle is Rattle's own directory.
RATTLE_SRC="$tmp/same" run 2 --with-source --dest "$tmp/same"
says "is a directory, pass another --dest"

# Every tar call names its members, so no proof cache can come out of an archive.
out="$(grep -E '(^|[^[:alnum:]_.-])tar +(-|[a-z]*x)' "$root/scripts/fetch-toolchain.sh" | grep -v '^ *#')" || fail "no tar call found"
! grep -vF "\"\$member\"" <<< "$out" || fail "tar call without explicit members"

echo "fetch-toolchain-test: ok"
