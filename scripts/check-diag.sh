#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# engine/diag/codes.txt is the registry of diagnostic codes, one "CODE severity meaning" per line, sorted by code.
# This checks that, and that engine/diag/src/codes.rt and docs/diagnostics.md hold the same table. In a printed
# diff, the "+" lines are what the file should have.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
codes=engine/diag/codes.txt rust=engine/diag/src/codes.rt docs=docs/diagnostics.md
fail=0

if grep -nvE '^[A-Z]{3}[0-9]{3} (error|warning|info|retired) [^ "\|][^"\|]*$' "$codes"; then
  echo "$codes: the lines above are not 'CODE error|warning|info|retired meaning' (no \", \\ or | in a meaning)"
  fail=1
fi
if ! cut -d ' ' -f 1 "$codes" | sort -c -u; then
  echo "$codes: not sorted by code, or a code is there twice"
  fail=1
fi

rust_table() {
  echo "pub static CODES: [Entry; $(grep -c '' "$codes")] = ["
  awk '
    BEGIN {
      severity["error"] = "Some(Severity::Error)"
      severity["warning"] = "Some(Severity::Warning)"
      severity["info"] = "Some(Severity::Info)"
      severity["retired"] = "None"
    }
    {
      code = $1; level = severity[$2]; sub(/^[^ ]* [^ ]* /, "")
      printf "    Entry { code: *b\"%s\", severity: %s, meaning: \"%s\" },\n", code, level, $0
    }' "$codes"
  echo "];"
}
docs_table() {
  echo "| Code | Severity | Meaning |"
  echo "|---|---|---|"
  awk '{
    code = $1; level = $2; sub(/^[^ ]* [^ ]* /, "")
    printf "| <a id=\"%s\"></a>%s | %s | %s |\n", tolower(code), code, level, $0
  }' "$codes"
}
diff -u -L "$rust" -L "$codes" <(sed -n '/^pub static CODES/,/^];/p' "$rust") <(rust_table) || fail=1
diff -u -L "$docs" -L "$codes" <(grep '^|' "$docs") <(docs_table) || fail=1
exit $fail
