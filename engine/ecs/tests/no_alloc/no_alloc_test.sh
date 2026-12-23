#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The program exits with 0 only if 1,000 ticks of its schedule made no call to the allocator.
set -euo pipefail
engine/ecs/tests/no_alloc/no_alloc
