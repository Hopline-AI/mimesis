#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Tests scripts/ci-setup.sh, only ever as a dry run, the two files it reads, scripts/install-mesa.sh, and how
# scripts/gate.sh calls bazel. The scripts run from a throwaway repo root with stubs on PATH, so nothing touches the
# machine.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME=/home/runner PATH="$tmp/bin:$PATH"
unset RUNNER_OS RUNNER_ARCH MIMESIS_BAZEL_CONFIG MIMESIS_REQUIRE_RATTLE

out=""
fail() { printf 'FAIL: %s\n%s\n' "$1" "$out" >&2; exit 1; }
says() { grep -qE -- "$1" <<< "$out" || fail "output lacks: $1"; }
lacks() { if grep -qE -- "$1" <<< "$out"; then fail "output has: $1"; fi; }
stub() { mkdir -p "$(dirname "$1")"; printf '#!/bin/sh\n%s\n' "$2" > "$1"; chmod +x "$1"; }

mkdir -p "$tmp/repo/scripts"
cd "$tmp" # not the repo root: ci-setup.sh has to find it
cp "$root"/scripts/{ci-setup.sh,install-mesa.sh,gate.sh,ci-packages.txt,mesa-snapshot.txt} "$tmp/repo/scripts/"
printf '\n# Comments and blank lines are fine\nlast-package\n' >> "$tmp/repo/scripts/ci-packages.txt"
for tool in "$tmp"/bin/{sudo,apt-get,tee,dpkg-query} "$tmp/repo/scripts/fetch-toolchain.sh"; do
  stub "$tool" "echo \"+ \${0##*/} \$*\" >> '$tmp/executed'"
done
# shellcheck disable=SC2016 # the stub expands it
stub "$tmp/bin/swapon" 'echo "${ACTIVE_SWAP:-/mnt/swapfile}"' # a runner can have a swap file of its own
# shellcheck disable=SC2016
stub "$tmp/bin/df" 'printf "Filesystem 1024-blocks Used Available Capacity Mounted on\nx 1 1 $((FREE_GIB * 1048576)) 1%% /mnt\n"'

# The files that ci-setup.sh reads
id="$(cat "$root/scripts/mesa-snapshot.txt")"
[[ "$id" =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || fail "scripts/mesa-snapshot.txt must hold one snapshot ID, not: $id"
# The snapshot server answers a date in the future with today's packages, so that would pin nothing.
[[ "$id" < "$(date -u +%Y%m%dT%H%M%SZ)" ]] || fail "$id in scripts/mesa-snapshot.txt is in the future"
if grep mesa-vulkan-drivers "$root/scripts/ci-packages.txt"; then fail "install-mesa.sh installs Mesa, not apt"; fi

# dry_run EXIT_CODE [NAME=VALUE...]: runs ci-setup.sh --dry-run with these variables, checks that it executed nothing
dry_run() {
  local want="$1" got=0
  shift
  out="$(env "$@" "$tmp/repo/scripts/ci-setup.sh" --dry-run 2>&1)" || got=$?
  [[ "$got" == "$want" ]] || fail "exit $got, want $want: $*"
  [[ ! -e "$tmp/executed" ]] || fail "a dry run executed: $(cat "$tmp/executed")"
  [[ ! -e "$tmp/repo/user.bazelrc" ]] || fail "a dry run wrote user.bazelrc"
}
runner=(RUNNER_OS=Linux RUNNER_ARCH=X64)

# All the output, so that no step can get lost unnoticed: a dry run is the only run before the one in CI.
packages="$(grep -v '^#' "$tmp/repo/scripts/ci-packages.txt" | xargs)" # on one line
expected="+ sudo fallocate -l 16G /mnt/mimesis-swap
+ sudo chmod 600 /mnt/mimesis-swap
+ sudo mkswap /mnt/mimesis-swap
+ sudo swapon /mnt/mimesis-swap
+ sudo apt-get update
+ sudo apt-get install -y $packages
+ sudo apt-get update
+ sudo apt-get update --snapshot $id
+ sudo apt-get install -y --snapshot $id --allow-downgrades mesa-vulkan-drivers/noble-updates libllvm20/noble-updates
+ env RATTLE_SRC=/home/runner/rattle-src scripts/fetch-toolchain.sh --with-source
+ sudo install -d -o $(id -un) /mnt/mimesis-bazel
+ tee -a user.bazelrc
startup --output_base=/mnt/mimesis-bazel
common --override_module=rattle=/home/runner/rattle-src/rattle"
dry_run 0 "${runner[@]}" FREE_GIB=70
out="$(diff <(echo "$expected") <(echo "$out"))" || fail "wrong output (< expected, > printed):"

# A second run on the same machine, after a later step failed
dry_run 0 "${runner[@]}" FREE_GIB=70 ACTIVE_SWAP=/mnt/mimesis-swap
lacks '^\+ .*mimesis-swap'
says '^\+ sudo apt-get update$'

# 12 GiB of /mnt stay free
dry_run 0 "${runner[@]}" FREE_GIB=20
says '^\+ sudo fallocate -l 8G '
dry_run 0 "${runner[@]}" FREE_GIB=12
lacks 'fallocate|swapon'

dry_run 2 RUNNER_OS=Linux RUNNER_ARCH=ARM64 FREE_GIB=70
lacks '^\+'
dry_run 2 RUNNER_OS=Windows RUNNER_ARCH=X64 FREE_GIB=70
lacks '^\+'
dry_run 2 FREE_GIB=70
lacks '^\+'

# A step that fails, here install-mesa.sh, stops the setup.
rm "$tmp/repo/scripts/mesa-snapshot.txt"
dry_run 1 "${runner[@]}" FREE_GIB=70
lacks 'fetch-toolchain'
echo "$id" > "$tmp/repo/scripts/mesa-snapshot.txt"

# A dry run can't show that run() executes its command and stops at one that fails, so it is tried on its own.
run="$(sed -n '/^run() {/,/^}/p' "$root/scripts/ci-setup.sh")"
if out="$(bash -ec "dry=; $run; run echo executed; run false" 2>&1)"; then fail "run() in ci-setup.sh hides a failure"; fi
says '^executed$'

# install-mesa.sh not as a dry run: the sudo stub must get every command that it prints.
stub "$tmp/bin/dpkg-query" 'echo "libc6 (>= 2.38), libllvm20 (>= 1:20.1.0)"'
out="$("$tmp/repo/scripts/install-mesa.sh" 2>&1)" || fail "install-mesa.sh failed"
out="$(diff <(echo "$out") "$tmp/executed" 2>&1)" || fail "install-mesa.sh didn't execute (>) what it printed (<):"
stub "$tmp/bin/sudo" "[ \$2 != install ]" # apt-get install fails
if out="$("$tmp/repo/scripts/install-mesa.sh" 2>&1)"; then fail "install-mesa.sh passed although apt-get failed"; fi
stub "$tmp/bin/sudo" :
stub "$tmp/bin/dpkg-query" 'echo "libc6 (>= 2.38), libllvm21 (>= 1:21.1.0)"'
if out="$("$tmp/repo/scripts/install-mesa.sh" 2>&1)"; then fail "install-mesa.sh accepted a Mesa with another LLVM"; fi
says "doesn't use libllvm20"

# gate.sh, with everything around the bazel call stubbed
grep -oE 'scripts/[a-z0-9-]+\.sh' "$root/scripts/gate.sh" | sort -u | while read -r script; do stub "$tmp/repo/$script" :; done
stub "$tmp/repo/scripts/tests/stub-test.sh" :
stub "$tmp/bin/shellcheck" :
stub "$tmp/bin/bazel" 'echo "bazel got: $*"'
out="$(MIMESIS_BAZEL_CONFIG=ci "$tmp/repo/scripts/gate.sh" 2>&1)" || fail "gate.sh failed"
says '^\+ bazel test --config=ci //\.\.\.$'
says '^bazel got: test --config=ci //\.\.\.$'
out="$("$tmp/repo/scripts/gate.sh" 2>&1)" || fail "gate.sh failed"
says '^bazel got: test //\.\.\.$'
stub "$tmp/bin/bazel" 'exit 3'
if out="$("$tmp/repo/scripts/gate.sh" 2>&1)"; then fail "gate.sh passed although bazel failed"; fi

echo "ci-setup-test: ok"
