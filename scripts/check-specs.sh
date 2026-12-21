#!/usr/bin/env bash
# Every spec has the header block and the required sections, and the index lists it.
set -euo pipefail
cd "$(dirname "$0")/../specs"
fail=0
for f in [0-9][0-9][0-9][0-9]-*.md; do
  [[ "$f" == 0000-template.md ]] && continue
  for h in '^- Status: (Draft|Accepted|Implemented|Rejected|Superseded by [0-9]{4})$' '^- Owner: ' '^- Epic: ' '^- Depends on: '; do
    grep -Eq "$h" "$f" || { echo "$f: missing header matching /$h/"; fail=1; }
  done
  for s in Summary Motivation Design Verification Non-goals 'Open questions' Issues; do
    grep -q "^## $s\$" "$f" || { echo "$f: missing section '## $s'"; fail=1; }
  done
  grep -q "($f)" README.md || { echo "$f: not listed in specs/README.md index"; fail=1; }
done
exit $fail
