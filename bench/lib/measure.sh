#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The measuring tools of bench/run.sh (specs/0012-benchmarks.md, "Harness"). bench/lib/result.py reads what they write.
#
#   measure.sh missing S|R|B
#       One "tool: why" line for each tool the track needs that is missing or doesn't work here.
#   measure.sh run DIR [--pin CPU] [--perf] [--time] -- COMMAND...
#       Runs COMMAND with its stdout and stderr in DIR/stdout and DIR/stderr: under taskset -c CPU, under
#       perf stat -x, (counters in DIR/perf.csv) and under GNU time -v (peak RSS in DIR/time.txt), as asked.
#   measure.sh hyperfine JSON ARGS...
#       hyperfine ARGS..., its results in JSON (hyperfine --export-json).
#
# perf stat counts for an unprivileged user only while kernel.perf_event_paranoid is 2 or lower (user-space counts
# at 2). Some distributions ship 3 or 4. Only root can lower it (sysctl kernel.perf_event_paranoid=2); the harness
# never changes it, and `missing S` says so. Dropping the page cache for cold startup needs root in the same way.
set -euo pipefail

EVENTS=cycles,instructions,cache-misses,branch-misses
CPU=2

gnu_time() {
  local bin
  bin="$(type -P time)" || return 1
  "$bin" "$@"
}

works() {
  case "$1" in
    taskset) taskset -c "$CPU" true ;;
    perf) perf stat "-x," -o /dev/null -e "$EVENTS" true ;;
    time) gnu_time -v -o /dev/null true ;;
    hyperfine) hyperfine --version ;;
    strip) command -v strip ;;
    scc) scc --version ;;
    drop_caches) [[ -w /proc/sys/vm/drop_caches ]] ;;
  esac >/dev/null 2>&1
}

why() {
  case "$1" in
    taskset) echo "taskset -c $CPU fails: no util-linux, or no CPU $CPU" ;;
    perf)
      if ! command -v perf >/dev/null; then echo "no perf (linux-tools)"; return; fi
      echo "perf stat can't count $EVENTS: kernel.perf_event_paranoid is" \
        "$(cat /proc/sys/kernel/perf_event_paranoid 2>/dev/null || echo unreadable) and must be 2 or lower," \
        "which only root can set: sysctl kernel.perf_event_paranoid=2" ;;
    time) echo "no GNU time with -v (the time package)" ;;
    hyperfine) echo "no hyperfine" ;;
    strip) echo "no strip (binutils)" ;;
    scc) echo "no scc" ;;
    drop_caches) echo "can't write /proc/sys/vm/drop_caches for cold startup: run track B as root" ;;
  esac
}

case "${1:-}" in
  missing)
    case "${2:-}" in
      S) tools="taskset perf time" ;;
      R) tools="time" ;;
      B) tools="hyperfine strip scc drop_caches" ;;
      *) echo "usage: measure.sh missing S|R|B" >&2; exit 2 ;;
    esac
    for tool in $tools; do
      if ! works "$tool"; then echo "$tool: $(why "$tool")"; fi
    done
    ;;
  run)
    dir="$2" pin="" perf=0 time=0
    shift 2
    while (( $# )) && [[ "$1" != -- ]]; do
      case "$1" in
        --pin) pin="$2"; shift ;;
        --perf) perf=1 ;;
        --time) time=1 ;;
        *) echo "measure.sh run: unknown option $1" >&2; exit 2 ;;
      esac
      shift
    done
    shift
    command=("$@")
    if (( time )); then command=("$(type -P time)" -v -o "$dir/time.txt" -- "${command[@]}"); fi
    if (( perf )); then command=(perf stat "-x," -o "$dir/perf.csv" -e "$EVENTS" -- "${command[@]}"); fi
    if [[ -n "$pin" ]]; then command=(taskset -c "$pin" "${command[@]}"); fi
    if ! "${command[@]}" > "$dir/stdout" 2> "$dir/stderr"; then
      echo "measure.sh: failed: ${command[*]}" >&2
      tail -n 20 "$dir/stderr" >&2
      exit 1
    fi
    ;;
  hyperfine)
    json="$2"
    shift 2
    hyperfine --export-json "$json" "$@"
    ;;
  *) echo "usage: measure.sh missing S|R|B | run DIR [--pin CPU] [--perf] [--time] -- COMMAND... | hyperfine JSON ARGS..." >&2; exit 2 ;;
esac
