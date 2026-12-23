#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Runs bench/tests: the budget checker on fixture budgets, and the racer reference simulation.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -m unittest discover -s bench/tests -q
echo "bench-test: ok"
