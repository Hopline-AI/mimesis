#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The generated files must be what tools/schemagen makes of the schema files (specs/0009-assets-schema.md). This fails
# when one was edited by hand or a schema edit wasn't regenerated, with schemagen's SCH011 line for each stale file.
# Building schemagen needs a Rattle toolchain; without one this skips, as the gate's Rattle step does.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! scripts/rattle-env.sh >/dev/null 2>&1; then
  echo "no Rattle toolchain found: skipped the generated-files check (docs/BUILDING-RATTLE.md)"
  exit 0
fi
if ! bazel run ${MIMESIS_BAZEL_CONFIG:+"--config=$MIMESIS_BAZEL_CONFIG"} //tools/schemagen -- --check; then
  echo "generated files are out of date: run \`bazel run //tools/schemagen\` and commit what it writes" >&2
  exit 1
fi
