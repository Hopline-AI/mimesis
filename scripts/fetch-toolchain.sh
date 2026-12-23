#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Installs the prebuilt Rattle compiler pinned in toolchain/pins.tsv, so nobody has to bootstrap one.
#   scripts/fetch-toolchain.sh [--with-source] [--dest DIR] [--source NAME] [--force]
#     --with-source  also clone the Rattle sources at RATTLE_REV into RATTLE_SRC (default ../rattle)
#     --dest DIR     install into DIR instead of RATTLE_SRC/rattle/build
#     --source NAME  use only this source from the pins file
#     --force        download even if the right compiler is already installed
# Only the compiler and its licence notices leave the archive, never anyone's proof caches, and nothing is
# installed unless the compiler's sha256 matches the pin.
# Safe to interrupt and to run twice at once: everything is prepared in private directories and moved into place.
# Exit codes: 0 installed or already there; 2 usage, missing tool, checkout problem or any other local failure, like a
# full disk; 3 a source answered, but none served the pinned compiler; 4 no source reachable.
set -Eeuo pipefail
trap 'exit 2' ERR # a command that isn't expected to fail has a local problem, and prints what it is
root="$(cd "$(dirname "$0")/.." && pwd)"
src="${RATTLE_SRC:-$root/../rattle}"
rev="$(cat "$root/RATTLE_REV")"
pins="${MIMESIS_TOOLCHAIN_PINS:-$root/toolchain/pins.tsv}"
usage="usage: scripts/fetch-toolchain.sh [--with-source] [--dest DIR] [--source NAME] [--force]"

die() { echo "$2" >&2; exit "$1"; }
need() { local t; for t in "$@"; do command -v "$t" >/dev/null || die 2 "$t is not installed"; done; }
sha() { sha256sum < "$1" | cut -d' ' -f1; }

dest_dir="$src/rattle/build" only="" with_source=0 force=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --with-source) with_source=1 ;;
    --force) force=1 ;;
    --dest | --source)
      [[ -n "${2:-}" && "$2" != -* ]] || die 2 "$usage"
      if [[ "$1" == --dest ]]; then dest_dir="$2"; else only="$2"; fi
      shift ;;
    *) die 2 "$usage" ;;
  esac
  shift
done
dest="$dest_dir/rattle"
check_dest() { [[ ! -d "$dest" ]] || die 2 "$dest is a directory, pass another --dest"; }
check_dest
[[ -r "$pins" ]] || die 2 "cannot read $pins"
need sha256sum

tmp="$(mktemp -d "${TMPDIR:-/tmp}/fetch-toolchain.XXXXXX")" stage="" new=""
# Signals are ignored here, because deleting the staged clone takes seconds and half of one would stay for good.
trap 'trap "" HUP INT TERM; rm -rf "$tmp" "$stage" "$new" || true' EXIT

# Runs git on $src with the .git of the staged clone. No fsmonitor here and in the checkout: its daemon doesn't survive
# moving .git, and the next git command would wait for it forever.
src_git() { git -C "$src" -c core.fsmonitor=false --git-dir="${stage##*/}/.git" --work-tree=. "$@"; }
# Lists the files of the staged clone that are missing or different in $src. Not git status: it calls a file modified
# when a parallel run puts it there at the wrong moment.
diff_source() { src_git diff --no-ext-diff --name-only "$@"; }

# Clones Rattle at $rev into $src, which may already hold a compiler. The checkout is the slow part (it downloads
# the file contents), so it runs in a private directory. Its finished files are then hard-linked into $src, and
# .git comes last. So $src never has a .git without its files, and files left by a killed run are simply reused.
clone_source() {
  need git
  mkdir -p "$src"
  stage="$(mktemp -d "$src/.clone.XXXXXX")"
  git clone -q --filter=blob:none --no-checkout https://github.com/anthropics/rattle "$stage/tree" ||
    die 2 "could not clone the Rattle sources"
  git -C "$stage/tree" -c core.fsmonitor=false checkout -q --detach "$rev" || die 2 "could not check out $rev"
  mv "$stage/tree/.git" "$stage/.git"
  local differs
  # d: ignore missing files. But git also calls a file missing when there is a directory in its place, or a file in
  # place of its directory. --killed lists those.
  differs="$(diff_source --diff-filter=d && src_git ls-files --killed --directory)" ||
    die 2 "could not compare $src with Rattle $rev"
  [[ -z "$differs" ]] || die 2 "$src has no .git, and these files in it are not from Rattle $rev:
$differs"
  # Directories first: cp skips one that a parallel run creates at the same moment. What fails here, like linking a
  # file that is already there, is ignored, because the check after it decides. The second cp is for file systems
  # without hard links.
  (cd "$stage/tree" && find . -type d -print0) | (cd "$src" && xargs -0 mkdir -p) || true
  cp -RPl "$stage/tree/." "$src/" 2>/dev/null || cp -RPn "$stage/tree/." "$src/" 2>/dev/null || true
  if ! differs="$(diff_source)" || [[ -n "$differs" ]]; then die 2 "could not put the Rattle sources into $src"; fi
  # Moving into the parent fails if .git exists by now. Then another run was faster, and its checkout is used.
  mv -f "$stage/.git" "$src/" 2>/dev/null || [[ -e "$src/.git" ]] || die 2 "cannot write to $src"
}

if [[ "$with_source" == 1 ]]; then
  [[ -e "$src/.git" ]] || clone_source
  have="$(git -C "$src" rev-parse HEAD)"
  [[ "$have" == "$rev" ]] || die 2 "rattle checkout at $have, RATTLE_REV pins $rev"
  for left in "$src"/.clone.*; do
    [[ ! -d "$left" || "$left" == "$stage" ]] ||
      echo "$left is left over from a killed run: delete it, unless another run is busy right now" >&2
  done
fi

# reject REASON: says why the current source failed, unless the temp disk is full. That is not the source's fault.
reject() {
  head -c 65536 /dev/zero > "$work/space" || die 2 "cannot write to $tmp"
  echo "$name: $1" >&2
}

check_dest # again: the Rattle sources have a directory of that name
installed=""
if [[ -x "$dest" ]]; then installed="$(sha "$dest")"; fi
# curl 8.14 (macOS ships it) exits 0 for a failed download when --retry is on.
retry=3
if [[ "$(curl --version 2>/dev/null)" == "curl 8.14."* ]]; then retry=0; fi
status=2
# The second test keeps a last line without a newline.
while IFS=$'\t' read -r row_rev binary_sha name url archive_sha member notices || [[ -n "$row_rev" ]]; do
  [[ "$row_rev" == "$rev" ]] || continue
  [[ -z "$only" || "$name" == "$only" ]] || continue
  [[ -n "$notices" ]] || die 2 "$pins: the row for $name lacks a column"
  if [[ "$installed" == "$binary_sha" && "$force" == 0 ]]; then echo "ok $dest"; exit 0; fi
  need curl tar zstd
  # Checked before the download, on the closest directory that exists: a failed run must not create any.
  parent="$dest_dir"
  while [[ ! -e "$parent" ]]; do parent="$(dirname "$parent")"; done
  [[ -d "$parent" && -w "$parent" ]] || die 2 "cannot write to $parent"

  [[ "$status" == 3 ]] || status=4
  work="$tmp/work"
  rm -rf "$work"
  mkdir -p "$work/out"
  echo "trying $name: $url" >&2
  # The limits make a source that stalls count as unreachable instead of blocking the next one.
  if ! curl -fsSL --retry "$retry" --connect-timeout 20 --speed-limit 1000 --speed-time 30 \
    -o "$work/archive" "$url"; then
    reject "download failed"; continue
  fi
  status=3
  got="$(sha "$work/archive")"
  if [[ "$archive_sha" != - && "$got" != "$archive_sha" ]]; then
    reject "archive sha256 is $got, pinned $archive_sha"; continue
  fi
  IFS=, read -ra extra <<< "$notices"
  extracted=1
  tar --zstd -xf "$work/archive" -C "$work/out" "$member" "${extra[@]}" || extracted=0
  chmod -R u+rwX "$work/out" # directories that are read-only in the archive could not be deleted
  if [[ "$extracted" == 0 ]]; then
    reject "could not extract $member and its notices"; continue
  fi
  if [[ ! -f "$work/out/$member" ]]; then reject "$member is not a file"; continue; fi
  got="$(sha "$work/out/$member")"
  if [[ "$got" != "$binary_sha" ]]; then
    reject "compiler sha256 is $got, pinned $binary_sha"; continue
  fi

  # Notices first: once the compiler is there, a rerun says ok and copies nothing.
  mkdir -p "$dest_dir"
  new="$(mktemp -d "$dest_dir/.new.XXXXXX")"
  mkdir "$new/rattle-notices"
  for notice in "${extra[@]}"; do
    if [[ -d "$work/out/$notice" ]]; then notice="$notice/."; fi
    cp -R "$work/out/$notice" "$new/rattle-notices/"
  done
  install -m 0755 "$work/out/$member" "$new/rattle"
  # The move fails if there are notices already, maybe from a parallel run a moment ago.
  mv -f "$new/rattle-notices" "$dest_dir/" 2>/dev/null || cp -R "$new/rattle-notices/." "$dest_dir/rattle-notices/"
  mv -f "$new/rattle" "$dest"
  echo "installed rattle $binary_sha from $name -> $dest"
  exit 0
done < "$pins"
case "$status" in
  2) die 2 "no source ${only:+named $only }for Rattle $rev in $pins" ;;
  3) die 3 "no source served the pinned compiler" ;;
  *) die 4 "no source reachable" ;;
esac
