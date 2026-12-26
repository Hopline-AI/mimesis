#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The program exits with 0 only if 60 frames of snapshot_tick and extract over 1,000 entities made no call to the
# allocator.
set -euo pipefail
engine/render/tests/no_alloc/no_alloc
