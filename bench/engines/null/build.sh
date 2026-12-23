#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The null engine's release build: out/racer, the executable track B sizes and starts, is a copy of true(1).
# --clean deletes out/.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf out
if [[ "${1:-}" == --clean ]]; then exit 0; fi
mkdir out
cp "$(type -P true)" out/racer
