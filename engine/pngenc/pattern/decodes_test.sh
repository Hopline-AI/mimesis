#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: decodes_test.sh PATTERN CHECK. Writes the pattern's PNG and has CHECK decode it.
set -euo pipefail
png="${TEST_TMPDIR:-/tmp}/pattern.png"
"$1" > "$png"
python3 "$2" "$png"
