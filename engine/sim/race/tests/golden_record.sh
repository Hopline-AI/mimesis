#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: bazel run //engine/sim/race:golden_record -- KIND engine/sim/testdata/golden_KIND.replay
# Records the race's golden replay KIND (lap, melee, traffic or ai) again into the given file, relative to the
# workspace. Regenerating is a deliberate act: the PR must say why the hashes moved.
set -euo pipefail
if [[ $# -ne 3 ]]; then
  echo "usage: bazel run //engine/sim/race:golden_record -- KIND engine/sim/testdata/golden_KIND.replay"
  exit 2
fi
golden=$1
kind=$2
out=$3
if [[ $out != /* ]]; then
  if [[ -z ${BUILD_WORKSPACE_DIRECTORY:-} ]]; then
    echo "golden_record: run it with bazel run"
    exit 2
  fi
  out="$BUILD_WORKSPACE_DIRECTORY/$out"
fi
"$golden" record "$kind" > "$out.tmp"
mv "$out.tmp" "$out"
echo "wrote $out"
