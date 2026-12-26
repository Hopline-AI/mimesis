#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# gpu_cmd_dump DUMP FIXTURE EXPECTED BAD: the accepting fixture dumps to EXPECTED exactly, and a fixture with its
# magic broken is refused with exit 1 and the fault on stderr.
set -euo pipefail
dump=$1 fixture=$2 expected=$3
out=${TEST_TMPDIR:-$(mktemp -d)}
"$dump" "$fixture" > "$out/got.txt"
diff -u "$expected" "$out/got.txt"
{ printf '\x4e'; tail -c +2 "$fixture"; } > "$out/bad.bin"
status=0
"$dump" "$out/bad.bin" > "$out/bad.txt" 2> "$out/bad.err" || status=$?
if [[ $status != 1 || -s $out/bad.txt ]]; then
  echo "bad magic: exit $status, stdout $(wc -c < "$out/bad.txt") B" >&2
  exit 1
fi
grep -q 'BAD_MAGIC in the header' "$out/bad.err" || { cat "$out/bad.err" >&2; exit 1; }
status=0
"$dump" > /dev/null 2>&1 || status=$?
[[ $status == 2 ]] || { echo "no file: exit $status" >&2; exit 1; }
echo ok
