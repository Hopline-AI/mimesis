#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The committed generated files are what the committed schema gives. If this fails, run `bazel run //tools/schemagen`.
set -uo pipefail
tools/schemagen/schemagen --root . --check
