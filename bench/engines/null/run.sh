#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The null engine, with the CLI of specs/0012-benchmarks.md, "Engines and ports", and no simulation behind it, so
# bench/run.sh can be tested end to end with no engine installed. --sim and --render are null.py; --startup runs
# out/racer, which exits at once.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
if [[ "${1:-}" == --startup ]]; then exec "$here/out/racer"; fi
exec python3 "$here/null.py" "$@"
