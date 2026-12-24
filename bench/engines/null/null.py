#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""The null engine's --sim and --render: the racer slice's CLI with nothing behind it.

It prints bench/scene/expected.txt's checksums for the case up to its last tick, and logs how long each empty tick or
frame took: the floor under every engine's numbers.
"""

import argparse
import sys
import time
from pathlib import Path

GENERATION = 0  # edit.sh flips this between 0 and 1: track B's one-constant edit

SCENE = Path(__file__).resolve().parents[2] / "scene"
sys.path.insert(0, str(SCENE))
from reference import expected


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--sim", action="store_true")
    mode.add_argument("--render", action="store_true")
    parser.add_argument("--riders", type=int, required=True)
    parser.add_argument("--ticks", type=int)
    parser.add_argument("--frames", type=int)
    parser.add_argument("--inputs")
    parser.add_argument("--tick-log", type=Path)
    parser.add_argument("--frame-log", type=Path)
    args = parser.parse_args()
    length, log = (args.ticks, args.tick_log) if args.sim else (args.frames, args.frame_log)
    if length is None or log is None:
        parser.error("--sim needs --ticks and --tick-log, --render --frames and --frame-log")

    durations = [0] * length
    for t in range(length):
        start = time.monotonic_ns()
        durations[t] = time.monotonic_ns() - start
    for line in expected(SCENE / "expected.txt").get(args.riders, [])[1:]:
        if int(line.split()[1]) <= length:
            print(line)
    log.write_text("".join(f"{ns}\n" for ns in durations))


if __name__ == "__main__":
    main()
