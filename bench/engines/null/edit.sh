#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Track B's incremental edit for the null engine: flips GENERATION in null.py between 0 and 1.
set -euo pipefail
cd "$(dirname "$0")"
sed -e 's/^GENERATION = 0/GENERATION = 2/' -e 's/^GENERATION = 1/GENERATION = 0/' -e 's/^GENERATION = 2/GENERATION = 1/' \
  null.py > null.py.edit
mv null.py.edit null.py
