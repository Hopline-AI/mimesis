#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Runs the raylib port of the racer slice (specs/0012-benchmarks.md, "Engines and ports"); build it first with build.sh.
#   run.sh --sim    --riders N --ticks T --inputs FILE --tick-log FILE   track S: no window
#   run.sh --render --riders N --frames F --frame-log FILE               track R: 640x360 upscaled to 1280x720, uncapped
#   run.sh --startup                                                     the first presented frame, then exit 0
# Logs hold one tick or frame duration in nanoseconds per line; stdout holds the checksum lines.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
if [[ ! -x $here/out/racer ]]; then
  echo "run.sh: no $here/out/racer; run $here/build.sh first" >&2
  exit 2
fi
exec "$here/out/racer" --scene "$here/../../scene" "$@"
