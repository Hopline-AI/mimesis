#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Every y_ case must be read (exit 0, which also means it survives a write and a second read) and every n_ case
# refused (exit 1). Any other exit, such as a crash on deep nesting, fails too.
set -uo pipefail
here=tools/json/tests/suite
taken=0 refused=0 failed=0
for case in "$here"/cases/y_*.json "$here"/cases/n_*.json; do
  name=${case##*/}
  want=0; [[ $name == n_* ]] && want=1
  "$here/accepts" < "$case"; got=$?
  if [[ $got != "$want" ]]; then echo "$name: exit $got, want $want"; failed=$((failed + 1)); continue; fi
  if [[ $want == 0 ]]; then taken=$((taken + 1)); else refused=$((refused + 1)); fi
done
echo "$taken y_ cases taken, $refused n_ cases refused, $failed wrong"
# The counts guard against a glob that matched nothing.
[[ $failed == 0 && $taken == 95 && $refused == 188 ]]
