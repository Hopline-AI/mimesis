#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Checks every golden-image case under tests/golden with `mimesis golden check` (specs/0011-quality-guardrails.md,
# "Golden-image tests"). Run it from the repository root, or as `bazel test //tests/golden:golden_test`, whose data
# holds the cases.
#   golden.sh [MIMESIS]
set -euo pipefail
bin=${1:-bazel-bin/tools/mimesis/main/mimesis}
cases=()
if [[ -d tests/golden ]]; then
  mapfile -t cases < <(find -L tests/golden -name '*.case' | sort)
fi
if (( ${#cases[@]} == 0 )); then
  echo "golden: no cases under tests/golden"
  exit 0
fi
exec "$bin" golden check "${cases[@]}"
