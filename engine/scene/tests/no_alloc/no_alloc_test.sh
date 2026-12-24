#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The program exits with 0 only if 1,000 ticks of hierarchy changes and propagation made no call to the allocator.
set -euo pipefail
engine/scene/tests/no_alloc/no_alloc
