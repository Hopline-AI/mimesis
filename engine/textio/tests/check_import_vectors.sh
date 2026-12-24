#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# import_vectors.txt is exactly what gen_import_vectors.py writes.
set -euo pipefail
python3 engine/textio/tests/gen_import_vectors.py --check
