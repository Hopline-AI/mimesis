#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Records the programs' sizes in bytes, as built, in bench/out/sizes.json.
set -euo pipefail
out="$BUILD_WORKSPACE_DIRECTORY/bench/out"
mkdir -p "$out"
printf '{"hello": %d, "hello_ffi": %d}\n' "$(stat -Lc %s demo/hello/hello)" "$(stat -Lc %s demo/hello/hello_ffi)" |
  tee "$out/sizes.json"
