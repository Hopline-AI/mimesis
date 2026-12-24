#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Checks a port of the racer slice (specs/0012-benchmarks.md, "Verification"): for every case in
# bench/scene/expected.txt, `bench/engines/ENGINE/run.sh --sim` prints the same checksum lines, and its tick log has
# exactly T lines of positive integers. Build the port first. Exits 1 if any case fails.
#   bench/check-port.sh ENGINE
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -ne 1 ]]; then
  echo "usage: bench/check-port.sh ENGINE" >&2
  exit 2
fi
run=bench/engines/$1/run.sh
if [[ ! -f $run ]]; then
  echo "check-port: no $run" >&2
  exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

failed=0
while read -r riders ticks; do
  awk -v n="$riders" '$1 == "case" { on = ($2 == n) } on && $1 == "checksum"' bench/scene/expected.txt >"$tmp/want"
  start=$SECONDS
  : >"$tmp/ticks"
  if ! bash "$run" --sim --riders "$riders" --ticks "$ticks" --inputs bench/scene/inputs.txt \
      --tick-log "$tmp/ticks" >"$tmp/out"; then
    echo "case $riders: run.sh failed" >&2
    failed=1
    continue
  fi
  grep '^checksum ' "$tmp/out" >"$tmp/got" || true
  lines=$(wc -l <"$tmp/ticks" | tr -d ' ')
  bad=$(grep -cvE '^[1-9][0-9]*$' "$tmp/ticks" || true)
  if diff -u "$tmp/want" "$tmp/got" >"$tmp/diff"; then
    sums="$(wc -l <"$tmp/want" | tr -d ' ') checksums match"
  else
    sums="checksums differ from expected.txt"
    failed=1
  fi
  if [[ $lines == "$ticks" && $bad == 0 ]]; then
    log="$ticks ticks logged"
  else
    log="tick log has $lines lines, $bad of them not positive integers; want $ticks positive"
    failed=1
  fi
  echo "case $riders: $sums, $log ($((SECONDS - start)) s)"
  if [[ $sums != *match ]]; then cat "$tmp/diff" >&2; fi
done < <(awk '$1 == "case" { print $2, $3 }' bench/scene/expected.txt)
exit "$failed"
