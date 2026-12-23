#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests scripts/doctor.sh, offline. First on this machine, then on a made-up one where every check is ok, so each
# test can break one thing and expect exactly that check to change.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
top="$(mktemp -d)"
trap 'rm -rf "$top"' EXIT
tmp="$top/my friend's #1 files" # no path may break at a space, a quote or a #
unset RATTLE_SRC MIMESIS_TOOLCHAIN_PINS USE_BAZEL_VERSION BAZEL MACHINE FREE # the stubs below read the last three
# A git hook (scripts/ci-local.sh --install) exports GIT_DIR and friends; without this the commits below would
# land in the real repo.
while read -r var; do unset "$var"; done < <(git rev-parse --local-env-vars)

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }

# verify ID=STATUS...: $out is a complete JSON report where these checks have that status
verify() {
  python3 -c '
import json, sys
report = json.load(sys.stdin.buffer) # bytes, so that it must be UTF-8
got = {c["id"]: c["status"] for c in report["checks"]}
ids = "arch avx2 memory disk bazel cc rattle_src rattle_bin override sdl3 vulkan glslang"
assert list(got) == ids.split(), "wrong checks"
assert report["ok"] is ("fail" not in got.values()), "wrong ok"
for c in report["checks"]:
    assert c["status"] in ("ok", "warn", "fail") and c["detail"], c
    assert (c["hint"] == "") == (c["status"] == "ok"), c
for want in sys.argv[1:]:
    check, status = want.split("=")
    assert got[check] == status, "want " + want
' "$@" <<< "$out" || fail "wrong report, want: $*"
}

# This machine, without a Rattle checkout. CDPATH makes cd print where it goes when the script is started like this.
mkdir -p "$tmp/empty"
cd "$root"
got=0
out="$(CDPATH=. RATTLE_SRC="$tmp/empty" scripts/doctor.sh --json 2>&1)" || got=$?
[[ "$got" == 1 ]] || fail "exit $got without a Rattle checkout, want 1"
verify rattle_src=fail rattle_bin=fail

# The hash comes from the pins file.
! grep -E '[0-9a-f]{12}' "$root/scripts/doctor.sh" || fail "doctor.sh hard-codes a hash"
grep -q toolchain/pins.tsv "$root/scripts/doctor.sh" || fail "doctor.sh does not read toolchain/pins.tsv"

# The made-up machine. This copy of the script finds /proc and the Vulkan drivers in the current directory, and it
# runs with only $tmp/bin on PATH.
repo="$tmp/mimesis" src="$tmp/rattle" bin="$tmp/bin"
mkdir -p "$repo/scripts" "$repo/toolchain" "$repo/third_party/sdl3/prefix/include/SDL3" "$bin" "$tmp/host/proc" \
  "$tmp/host/usr/share/vulkan/icd.d" "$src/rattle/build"
sed -E 's#/(proc/|usr/share/vulkan|etc/vulkan)#\1#g' "$root/scripts/doctor.sh" > "$repo/scripts/doctor.sh"
chmod +x "$repo/scripts/doctor.sh"
cd "$tmp/host"
: > usr/share/vulkan/icd.d/lvp_icd.json
echo 9.3.1 > "$repo/.bazelversion"

for tool in awk bash cat cut dirname git grep iconv printf sed sha256sum tail xargs; do
  ln -s "$(type -P "$tool")" "$bin/$tool"
done
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$bin/$1"; chmod +x "$bin/$1"; }
# shellcheck disable=SC2016 # the stubs expand these when they run
{
  stub uname '[[ "$*" != -m ]] || echo "${MACHINE:-x86_64}"'
  stub df '[[ "${!#}" == */mimesis ]] || exit 1
    printf "Filesystem blocks Used Free Capacity Mounted\nmy disk 9 8 %s 7%% /my disk\n" "${FREE:-20971520}"'
  stub bazel '[[ ! -e .bazelversion ]] || echo "bazel ${BAZEL:-9.3.1}"' # some take the version from the workspace
  stub gcc '[ "$1" != -print-file-name=libstdc++.so ] || echo /usr/lib/libstdc++.so'
}
stub glslangValidator ""

mkdir "$tmp/home"
export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q "$src"
echo /build > "$src/rattle/.gitignore"
echo pinned > "$src/rattle/MODULE.bazel"
git -C "$src" add .
git -C "$src" commit -qm pinned
rev="$(git -C "$src" rev-parse HEAD)"
echo "$rev" > "$repo/RATTLE_REV"
compiler() { echo "$1" > "$src/rattle/build/rattle"; chmod +x "$src/rattle/build/rattle"; }
compiler good
pin() { printf '# comment\n0\t0\tother\n%s\t%s\tone\n%s\t%s\ttwo\n' "$rev" "$1" "$rev" "$1"; }
pin "$(sha256sum < "$src/rattle/build/rattle" | cut -d' ' -f1)" > "$repo/toolchain/pins.tsv"

cpu() { printf 'vendor_id\t: %s\nflags\t\t: %s\n' "$1" "$2" > proc/cpuinfo; }
memory() { printf 'MemTotal:       %s kB\nSwapCached:  1 kB\nSwapTotal:  %s kB\n' "$1" "$2" > proc/meminfo; }
healthy() { cpu GenuineIntel "fpu avx avx2 bmi2"; memory 25165824 0; }

# expect EXIT_CODE [ID=STATUS...]: these checks have that status, and all others are ok
expect() {
  local want="$1" got=0 all="" id
  shift
  out="$(PATH="$bin" "$repo/scripts/doctor.sh" --json 2>&1)" || got=$?
  [[ "$got" == "$want" ]] || fail "exit $got, want $want: $*"
  for id in arch avx2 memory disk bazel cc rattle_src rattle_bin override sdl3 vulkan glslang; do
    [[ " $*" == *" $id="* ]] || all+=" $id=ok"
  done
  # shellcheck disable=SC2086 # one argument per check
  verify $all "$@"
}
says() { grep -qF -- "$1" <<< "$out" || fail "output lacks: $1"; }

healthy
expect 0

# arch and avx2
MACHINE=aarch64 expect 1 arch=fail
cpu VirtualApple "fpu avx avx2"
expect 0 arch=warn
cpu GenuineIntel "fpu avx avx2x"
expect 1 avx2=fail
healthy
mkdir -p proc/sys/fs/binfmt_misc
: > proc/sys/fs/binfmt_misc/rosetta
expect 0 arch=warn
mv proc no-proc # macOS
MACHINE=arm64 expect 1 arch=fail avx2=fail memory=fail
mv no-proc proc
rm -r proc/sys

# memory and disk, in KiB on both sides of each limit
memory 12582911 9999999; expect 1 memory=fail
memory 12582912 9999999; expect 0 memory=warn
memory 16777215 9999999; expect 0 memory=warn
memory 16777216 9999999; expect 0
memory 16777216 0; expect 0 memory=warn
memory 25165823 0; expect 0 memory=warn
healthy
FREE=10485759 expect 1 disk=fail
FREE=10485760 expect 0 disk=warn
FREE=20971519 expect 0 disk=warn
FREE=- expect 1 disk=fail

# bazel. The apt package's wrapper fails if the pinned version is not installed.
BAZEL=9.4.0 expect 0 bazel=warn
says "bazel 9.4.0"
mv "$bin/bazel" "$tmp/bazel"
expect 1 bazel=fail
stub bazel "echo ERROR: not found; exit 1"
expect 0 bazel=warn
says "bazel --version prints no version"
# Bazelisk downloads a Bazel even for --version, unless it has no place to put one. This one fails like the real one.
export DOWNLOADS="$tmp/downloads"
# shellcheck disable=SC2016
{
  stub bazelisk '[[ "$BAZELISK_HOME" != /dev/null ]] || { echo "could not create directory /dev/null" >&2; exit 1; }
    echo "$HTTP_PROXY $HTTPS_PROXY except $NO_PROXY$no_proxy" >> "$DOWNLOADS"
    echo "could not download Bazel" >&2; exit 1'
  cp "$bin/bazelisk" "$bin/bazel"
  expect 0
  stub bazel 'exec bazelisk "$@"'
  expect 0
  [[ ! -e "$DOWNLOADS" ]] || fail "let Bazelisk download"
  stub bazel 'BAZELISK_HOME=/opt/bazelisk exec bazelisk "$@"'
  NO_PROXY="*" no_proxy="*" expect 0
  [[ "$(cat "$DOWNLOADS")" == "http://127.0.0.1:1 http://127.0.0.1:1 except " ]] ||
    fail "let Bazelisk on the network"
}
# It takes the version from the environment, then the repo's .bazeliskrc, then the one in the home directory.
echo "USE_BAZEL_VERSION = 7.0.0" > "$HOME/.bazeliskrc"
expect 0 bazel=warn
says "bazel 7.0.0"
says "remove USE_BAZEL_VERSION from $HOME/.bazeliskrc"
printf 'USE_BAZEL_VERSION=9.3.1\n#USE_BAZEL_VERSION=6.0.0\n' > "$repo/.bazeliskrc"
expect 0
USE_BAZEL_VERSION=8.0.0 expect 0 bazel=warn
says "bazel 8.0.0"
rm "$HOME/.bazeliskrc" "$repo/.bazeliskrc"
mv "$tmp/bazel" "$bin/bazel"

# cc
mv "$bin/gcc" "$bin/cc"
expect 0
mv "$bin/cc" "$tmp/gcc"
expect 1 cc=fail
# shellcheck disable=SC2016
stub gcc 'echo "${1#-print-file-name=}"' # what gcc says when there is no such file, as without g++
expect 1 cc=fail
mv "$tmp/gcc" "$bin/gcc"

# rattle_bin
compiler other
expect 1 rattle_bin=fail
compiler good
chmod -x "$src/rattle/build/rattle"
expect 1 rattle_bin=fail
compiler good
pin 0 > "$tmp/pins.tsv"
MIMESIS_TOOLCHAIN_PINS="$tmp/pins.tsv" expect 1 rattle_bin=fail
mv "$bin/sha256sum" "$tmp/sha256sum"
stub sha256sum "exit 1" # no hash on either side is not a match
MIMESIS_TOOLCHAIN_PINS="$tmp/none.tsv" expect 1 rattle_bin=fail
mv "$tmp/sha256sum" "$bin/sha256sum"

# rattle_src. Looking at the checkout must not write to it: git status likes to update the index and to start the
# fsmonitor. The GIT_DIR of a git hook must not matter.
touch -t 202001010000 "$src/rattle/MODULE.bazel"
cp "$src/.git/index" "$tmp/index"
stub fsmonitor "echo ran >> \"$tmp/fsmonitor.log\""
git -C "$src" config core.fsmonitor "\"$bin/fsmonitor\""
git init -q "$tmp/other"
GIT_DIR="$tmp/other/.git" expect 0
cmp "$src/.git/index" "$tmp/index" || fail "wrote to the Rattle checkout"
[[ ! -e "$tmp/fsmonitor.log" ]] || fail "started the fsmonitor"
git -C "$src" config --unset core.fsmonitor
odd="$tmp/a \"b\" \\c \$d"$'\t' # needs care in JSON and in a shell
ln -s "$src" "$odd"
: > "$src/rattle/new"
RATTLE_SRC="$odd" expect 0 rattle_src=warn override=warn
rm "$src/rattle/new"
echo changed > "$src/rattle/MODULE.bazel"
expect 0 rattle_src=warn
git -C "$src" checkout -q .
# In a clone without old file contents, a renamed file must not send git to the origin for them.
blob="$(git -C "$src" rev-parse HEAD:rattle/MODULE.bazel)"
mv "$src/.git/objects/${blob:0:2}/${blob:2}" "$tmp/blob"
git -C "$src" mv rattle/MODULE.bazel rattle/renamed
echo more >> "$src/rattle/renamed"
git -C "$src" add rattle/renamed
expect 0 rattle_src=warn
mv "$tmp/blob" "$src/.git/objects/${blob:0:2}/${blob:2}"
git -C "$src" reset -q --hard
git -C "$src" commit -qm newer --allow-empty
expect 1 rattle_src=fail
says "$(git -C "$src" rev-parse HEAD)"
git -C "$src" checkout -q "$rev"
mv "$src/.git/HEAD" "$tmp/HEAD"
expect 1 rattle_src=fail
says "not a git repository"
mv "$tmp/HEAD" "$src/.git/HEAD"
mv "$src/.git/index" "$tmp/index"
echo junk > "$src/.git/index"
expect 1 rattle_src=fail
says "index file smaller than expected"
mv "$tmp/index" "$src/.git/index"
RATTLE_SRC="$src/rattle" expect 1 rattle_src=fail rattle_bin=fail override=warn # inside a checkout is not one

# override. Bazel splits a line into words almost like a shell does. All of these were tried with Bazel 9.3.1.
rc() { echo "$1" > "$repo/user.bazelrc"; }
export RATTLE_SRC="$src"
expect 0 override=warn
ln -s "$src" "$HOME/rattle"
# Bazel uses common:foo only with --config=foo, test lines not for build, and drops %workspace%/.. from the path.
for lines in "# common --override_module=rattle=~/rattle/rattle" \
  $'# a comment goes on \\\ncommon --override_module=rattle=~/rattle/rattle' \
  $'common --jobs=3\ncommon:foo --override_module=rattle=~/rattle/rattle' \
  "test --override_module=rattle=~/rattle/rattle" \
  $'build --override_module=rattle=/other/rattle\ncommon --override_module=rattle=~/rattle/rattle' \
  $'common --override_module=rattle=/other/rattle\nalways --override_module=rattle=~/rattle/rattle' \
  "common --override_module=rattle=%workspace%/../rattle/rattle" \
  "common --override_module=rattle=~/rattle/rattle --override_module rattle=/other/rattle"; do
  rc "$lines"
  expect 0 override=warn
done
says "user.bazelrc points Bazel at /other/rattle\""
for lines in "always --override_module=rattle=~/rattle/rattle" "common \"--override_module=rattle=$src/rattle\"" "common --override_module=rattle=\"$src/rattle\"" \
  "  common --override_module=rattle=~/r\\attle/rattle# it's here" \
  $'common "--jobs=3\ncommon \\\r\n  --override_module=rattle=~/rattle/rattle\r' \
  $'build \\\n  --override_module  \'rattle=~/rattle/rattle\' --keep_going \\' \
  $'build --override_module=rattle=~/rattle/rattle\ncommon --override_module=rattle=/other/rattle'; do
  rc "$lines"
  expect 0
done
# The hint works for every path, adds a line with an absolute one, and Bazel uses that line whatever the file has. Some
# editors leave out the newline at the end.
for RATTLE_SRC in "$odd" ../rattle; do
  for line in "common --jobs=3" "build --override_module=rattle=/other/rattle"; do
    printf %s "$line" > "$repo/user.bazelrc"
    expect 0 override=warn
    bash -c "$(python3 -c '
import json, sys
print({c["id"]: c["hint"] for c in json.load(sys.stdin)["checks"]}["override"])' <<< "$out")"
    expect 0
    [[ "$(cat "$repo/user.bazelrc")" == "$line"$'\n'"${line%% *} --override_module=rattle=\"/"* ]] ||
      fail "the hint does not add the right line after: $line"
  done
done
grep -qF "\"$src/rattle\"" "$repo/user.bazelrc" || fail "the hint does not add $src/rattle"
# shellcheck disable=SC1003 # a path that needs every kind of JSON escape, and has a byte that is not UTF-8
RATTLE_SRC="$tmp/a \"b\" \\c"$'\t\n\351'"é" expect 1 rattle_src=fail rattle_bin=fail override=warn
says "é"
unset RATTLE_SRC

# Only platform/ needs these, so they never fail.
mkdir -p etc
mv usr/share/vulkan etc/vulkan
expect 0
rm -r "$repo/third_party/sdl3/prefix/include" etc "$bin/glslangValidator"
expect 0 sdl3=warn vulkan=warn glslang=warn

# Without --json: a line per check and a hint for everything that is not ok.
got=0
out="$(MACHINE=arm64 PATH="$bin" "$repo/scripts/doctor.sh" 2>&1)" || got=$?
[[ "$got" == 1 && "$(grep -cE '^(ok|warn|fail) ' <<< "$out")" == 12 && "$(grep -c '^ *hint: ' <<< "$out")" == 4 ]] ||
  fail "wrong output for people"
got=0
out="$("$root/scripts/doctor.sh" --nonsense 2>&1)" || got=$?
[[ "$got" == 2 ]] || fail "exit $got for a wrong option, want 2"

echo "doctor-test: ok"
