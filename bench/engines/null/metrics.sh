#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The null engine's own track B metrics: every line of null.py is unverified.
set -euo pipefail
cd "$(dirname "$0")"
printf '{"unverified_lines": %d}\n' "$(wc -l < null.py)"
