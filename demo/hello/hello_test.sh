#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Both programs exit with 0 and print exactly this line.
set -euo pipefail
echo 'hello from mimesis: (3, 4) + (1, 2), times 10, is (40, 60)' > "$TEST_TMPDIR/want"
for program in hello hello_ffi; do
  echo "$program"
  "demo/hello/$program" > "$TEST_TMPDIR/got"
  diff "$TEST_TMPDIR/want" "$TEST_TMPDIR/got"
done
