#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The racer slice's quick check (specs/0012-benchmarks.md, "The racer slice"): the committed track files are what
# bench/scene/gen_track.py makes from track.txt, and bench/scene/reference.py reproduces expected.txt's two smallest
# cases exactly. The larger cases take minutes, so only `reference.py --check` with no --cases runs them.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 bench/scene/gen_track.py --check
python3 bench/scene/reference.py --check --cases 8,64
