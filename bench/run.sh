#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The engine comparison's harness (specs/0012-benchmarks.md, "Harness"). Measures engines on one track and writes one
# result file per engine and case to the --out folder, each checked against bench/schema/result.schema.json, with
# machine.json and the raw measurements in its raw/ folder.
#
#   bench/run.sh --engine E[,E...] --track S|R|B [--riders N[,N...]] [--runs 10] [--out bench/results/<run_id>]
#                [--allow-vm] [--allow-noisy]
#
# S  For each case, --runs runs of 10,000 ticks interleaved across the engines, under taskset -c 2, perf stat and
#    GNU time, then as many unpinned (the -allcores files). Riders default to every case in bench/scene/expected.txt.
# R  For each case, --runs runs of 3,300 frames interleaved across the engines, under GNU time.
# B  Cold and incremental builds and warm and cold startup (hyperfine), the stripped executable's size, the shipped
#    folder's size, the port's lines of code (scc) and the port's own metrics.
#
# bench/lib/machine.sh refuses a machine whose numbers can't be published, and this script one without a measuring
# tool the track needs, unless --allow-vm (or, for a noisy CPU governor alone, --allow-noisy). Then every result says
# "publishable": false.
#
# An engine is a folder bench/engines/<E>/ holding VERSION (its version on line 1, its build flags on line 2),
# build.sh (a release build into out/, whose executable is out/racer; --clean deletes the build) and run.sh, with the
# spec's CLI. Track B also runs its edit.sh, which flips one constant in one source file, and its metrics.sh, which
# prints a JSON object of the metrics only the port can measure: unverified_lines, and mimesis's proof, startup-phase
# and heap metrics. bench/engines/null is the smallest engine there is.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
lib="$here/lib"
TICKS=10000 FRAMES=3300 CPU=2
USAGE="usage: bench/run.sh --engine E[,E...] --track S|R|B [--riders N[,N...]] [--runs N] [--out DIR] [--allow-vm] [--allow-noisy]"

die() { echo "run.sh: $*" >&2; exit 1; }

engines="" track="" riders="" runs=10 out="" allow_vm=0 allow_noisy=0
while (( $# )); do
  case "$1" in
    --allow-vm) allow_vm=1; shift; continue ;;
    --allow-noisy) allow_noisy=1; shift; continue ;;
    --engine|--track|--riders|--runs|--out) if (( $# < 2 )); then die "$1 needs a value"; fi ;;
    *) die "$USAGE" ;;
  esac
  case "$1" in
    --engine) engines="$2" ;;
    --track) track="$2" ;;
    --riders) riders="$2" ;;
    --runs) runs="$2" ;;
    --out) out="$2" ;;
  esac
  shift 2
done

[[ "$track" =~ ^[SRB]$ ]] || die "$USAGE"
[[ "$runs" =~ ^[1-9][0-9]*$ ]] || die "--runs is a whole number above 0, not $runs"
riders="${riders:-$(awk '$1 == "case" { printf "%s%s", sep, $2; sep = "," }' "$here/scene/expected.txt")}"
[[ "$riders" =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || die "--riders is a list of whole numbers like 8,64, not $riders"
IFS=, read -r -a cases <<< "$riders"
IFS=, read -r -a engine_list <<< "$engines"
(( ${#engine_list[@]} )) || die "$USAGE"
for e in "${engine_list[@]}"; do
  [[ "$e" =~ ^[a-z0-9_-]+$ && -x "$here/engines/$e/run.sh" && -x "$here/engines/$e/build.sh" ]] ||
    die "no engine $e: bench/engines/$e/ needs an executable run.sh and build.sh"
  if [[ "$track" == B && ! ( -x "$here/engines/$e/edit.sh" && -x "$here/engines/$e/metrics.sh" ) ]]; then
    die "track B needs an executable edit.sh and metrics.sh in bench/engines/$e/"
  fi
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
allow=()
if (( allow_vm )); then allow+=(--allow-vm); fi
if (( allow_noisy )); then allow+=(--allow-noisy); fi
publishable="$(bash "$lib/machine.sh" ${allow[@]+"${allow[@]}"} "$tmp/machine.json")"
missing="$(bash "$lib/measure.sh" missing "$track")"
if [[ -n "$missing" ]]; then
  while IFS= read -r line; do echo "run.sh: missing $line" >&2; done <<< "$missing"
  (( allow_vm )) || die "refusing to run without them. --allow-vm runs anyway, unpublishable"
  publishable=false
fi
has() { ! grep -q "^$1:" <<< "$missing"; }

host="$(uname -n)"
out="${out:-$here/results/$(date -u +%Y-%m-%dT%H-%MZ)-${host%%.*}}"
mkdir -p "$(dirname "$out")"
mkdir "$out" 2>/dev/null || die "$out exists already: pass another --out"
out="$(cd "$out" && pwd)"
run_id="$(basename "$out")"
mkdir "$out/raw"
mv "$tmp/machine.json" "$out/raw/"
commit="$(git -C "$here" describe --always --dirty --abbrev=40 2>/dev/null || echo unknown)"

measure() { bash "$lib/measure.sh" "$@"; }
result() {
  python3 "$lib/result.py" --machine "$out/raw/machine.json" --run-id "$run_id" --commit "$commit" \
    --publishable "$publishable" "$@"
}

# build E: a plain release build of one engine, logged in raw/E/build.log.
build() {
  mkdir -p "$out/raw/$1"
  (cd "$here/engines/$1" && ./build.sh) > "$out/raw/$1/build.log" 2>&1 ||
    die "bench/engines/$1/build.sh failed: see $out/raw/$1/build.log"
}

# rounds TRACK N NAME [CPU]: --runs rounds of every engine in turn on one case of track S or R, pinned to CPU if given,
# then each engine's result in E-NAME.json, from the raw measurements in raw/E/NAME/run-K/.
rounds() {
  local track="$1" n="$2" name="$3" cpu="${4:-}" k e run length=$TICKS options pin=()
  if [[ "$track" == R ]]; then length=$FRAMES; fi
  if [[ -n "$cpu" ]]; then pin=(--pin "$cpu"); fi
  options=(${tools[@]+"${tools[@]}"} ${pin[@]+"${pin[@]}"})
  for ((k = 1; k <= runs; k++)); do
    for e in "${engine_list[@]}"; do
      run="$out/raw/$e/$name/run-$k"
      mkdir -p "$run"
      echo "run.sh: $e $name, run $k of $runs" >&2
      if [[ "$track" == S ]]; then
        measure run "$run" ${options[@]+"${options[@]}"} -- "$here/engines/$e/run.sh" --sim --riders "$n" \
          --ticks "$length" --inputs "$here/scene/inputs.txt" --tick-log "$run/log"
      else
        measure run "$run" ${options[@]+"${options[@]}"} -- "$here/engines/$e/run.sh" --render --riders "$n" \
          --frames "$length" --frame-log "$run/log"
      fi
    done
  done
  for e in "${engine_list[@]}"; do
    result --engine "$e" --track "$track" --riders "$n" --length "$length" ${pin[@]+"${pin[@]}"} \
      --raw "$out/raw/$e/$name" --out "$out/$e-$name.json"
  done
}

# track_b E: builds, sizes, startup and lines of code of one engine, in E-B.json.
track_b() {
  local e="$1" raw="$out/raw/$1/B"
  mkdir -p "$raw"
  echo "run.sh: $e B" >&2
  (
    cd "$here/engines/$e"
    ./build.sh > "$raw/build.log" 2>&1 || die "bench/engines/$e/build.sh failed: see $raw/build.log"
    if has hyperfine; then
      measure hyperfine "$raw/cold.json" --runs 5 --prepare './build.sh --clean' './build.sh'
      # An even number of edits puts the source back as it was, and the last build is of that source.
      measure hyperfine "$raw/incremental.json" --runs 6 --prepare ./edit.sh ./build.sh
    fi
    if [[ "$e" == mimesis ]]; then
      cp out/racer "$raw/racer" # a joined Rattle program is measured as built: strip would break it
    elif has strip; then
      strip -o "$raw/racer" out/racer
    fi
    if has hyperfine; then
      measure hyperfine "$raw/startup-warm.json" --warmup 3 './run.sh --startup'
      if has drop_caches; then
        measure hyperfine "$raw/startup-cold.json" --prepare 'sync; echo 3 > /proc/sys/vm/drop_caches' './run.sh --startup'
      fi
    fi
    if has scc; then scc --format json --exclude-dir out . > "$raw/scc.json"; fi
    ./metrics.sh > "$raw/metrics.json"
  )
  result --engine "$e" --track B --raw "$raw" --out "$out/$e-B.json"
}

if [[ "$track" == B ]]; then
  for e in "${engine_list[@]}"; do track_b "$e"; done
else
  for e in "${engine_list[@]}"; do build "$e"; done
  tools=()
  if has time; then tools+=(--time); fi
  if [[ "$track" == S ]] && has perf; then tools+=(--perf); fi
  for n in "${cases[@]}"; do
    if [[ "$track" == R ]]; then
      rounds R "$n" "R-$n"
    elif has taskset; then
      rounds S "$n" "S-$n" "$CPU"
      rounds S "$n" "S-$n-allcores"
    else
      echo "run.sh: taskset doesn't work here: no pinned runs" >&2
      rounds S "$n" "S-$n-allcores"
    fi
  done
fi
results=("$out"/*.json)
echo "run.sh: ${#results[@]} results in $out" >&2
