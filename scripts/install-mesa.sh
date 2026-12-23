#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Installs Mesa's software Vulkan driver (lavapipe) from the Ubuntu 24.04 snapshot in scripts/mesa-snapshot.txt.
# Golden images depend on the exact version, and Ubuntu's normal archive only has the newest.
#   scripts/install-mesa.sh [--dry-run]
#     --dry-run  only print the commands
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -gt 0 && "$*" != --dry-run ]]; then echo "usage: scripts/install-mesa.sh [--dry-run]" >&2; exit 2; fi
dry="${1:-}"

run() {
  printf '+'; printf ' %q' "$@"; echo
  [[ -n "$dry" ]] || "$@"
}

id="$(cat scripts/mesa-snapshot.txt)"
llvm=libllvm20 # compiles lavapipe's shaders, so it is pinned too
# The plain update comes first: from its result apt knows which archives have snapshots.
run sudo apt-get update
run sudo apt-get update --snapshot "$id"
# With /noble-updates apt installs the snapshot's version even if the runner image comes with a newer one.
run sudo apt-get install -y --snapshot "$id" --allow-downgrades "mesa-vulkan-drivers/noble-updates" "$llvm/noble-updates"
if [[ -z "$dry" && "$(dpkg-query -W -f '${Depends}' mesa-vulkan-drivers)" != *"$llvm"* ]]; then
  echo "the Mesa in snapshot $id doesn't use $llvm: change it in scripts/install-mesa.sh" >&2
  exit 1
fi
