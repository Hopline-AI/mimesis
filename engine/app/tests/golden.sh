#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# Usage: golden.sh GOLDEN MODE FILE...
# Runs the golden tool (engine/app/tests/golden) as a test: `verify` checks golden.replay, `noalloc` counts the
# allocator calls of 1,000 ticks. It passes if the tool exits 0.
set -euo pipefail
exec "$@"
