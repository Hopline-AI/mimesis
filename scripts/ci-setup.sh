#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Prepares a fresh GitHub-hosted x86-64 Linux runner: swap, packages, the pinned Mesa, the Rattle toolchain in
# ~/rattle-src, and user.bazelrc. Then run RATTLE_SRC=~/rattle-src MIMESIS_BAZEL_CONFIG=ci scripts/gate.sh
#   scripts/ci-setup.sh [--dry-run]
#     --dry-run  only print the commands
# To see them on another Linux machine: RUNNER_OS=Linux RUNNER_ARCH=X64 scripts/ci-setup.sh --dry-run
# Exits 2 on wrong usage or another kind of machine.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -gt 0 && "$*" != --dry-run ]]; then echo "usage: scripts/ci-setup.sh [--dry-run]" >&2; exit 2; fi
dry="${1:-}"
if [[ "${RUNNER_OS:-}" != Linux || "${RUNNER_ARCH:-}" != X64 ]]; then
  echo "needs a runner with RUNNER_OS=Linux and RUNNER_ARCH=X64, not '${RUNNER_OS:-}' and '${RUNNER_ARCH:-}'" >&2
  exit 2
fi

run() {
  printf '+'; printf ' %q' "$@"; echo
  [[ -n "$dry" ]] || "$@"
}

# Proving Rattle's standard library can take more memory than the runner's 16 GiB.
free="$(df -Pk /mnt | awk 'NR == 2 { print int($4 / 1048576) }')" # GiB
swap=$((free - 12 < 16 ? free - 12 : 16))
if swapon --show=NAME --noheadings | grep -xF /mnt/mimesis-swap >/dev/null; then
  echo "swap is already on, from an earlier run" >&2 # fallocate would fail: "Text file busy"
elif ((swap > 0)); then
  run sudo fallocate -l "${swap}G" /mnt/mimesis-swap
  run sudo chmod 600 /mnt/mimesis-swap
  run sudo mkswap /mnt/mimesis-swap
  run sudo swapon /mnt/mimesis-swap
else
  echo "no swap added: only $free GiB free on /mnt" >&2
fi

packages="$(grep -v '^#' scripts/ci-packages.txt)"
run sudo apt-get update
# shellcheck disable=SC2086 # one argument per package
run sudo apt-get install -y $packages
scripts/install-mesa.sh ${dry:+"$dry"}

rattle="$HOME/rattle-src"
run env RATTLE_SRC="$rattle" scripts/fetch-toolchain.sh --with-source

# GitHub guarantees only 14 GB on the root disk. /mnt is a second disk on some runners, and a plain folder on others.
run sudo install -d -o "$(id -un)" /mnt/mimesis-bazel
bazelrc="startup --output_base=/mnt/mimesis-bazel
common --override_module=rattle=$rattle/rattle"
# In a dry run, cat prints what tee would have read.
{ run tee -a user.bazelrc; [[ -z "$dry" ]] || cat; } <<< "$bazelrc"
