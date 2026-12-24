#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""The racer slice's canonical simulation (specs/0012-benchmarks.md, "The racer slice"). Python 3 stdlib only.

For each case it prints `case N T`, then `checksum TICK HEX16` once TICK ticks have run, for every multiple of 1,000
and for the last tick. expected.txt is this script's output for every case. With --check it compares its lines with
expected.txt instead, and exits 1 on any difference.

All arithmetic is on integers. Python's >> on a negative number rounds down, as the spec's arithmetic shift does,
and every / in the spec has non-negative operands, so it is // here.
"""

import argparse
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
W = 512
CASES = (8, 64, 512, 2048, 10240)
TICKS = 10_000
EVERY = 1_000
SEED = 0x2545F491
NEAR = 1500  # the stun distance, and the grid's cell size
BUMP = 1200


def isqrt(n):
    """The floor of the square root of n >= 0, by Newton's method from above."""
    if n < 2:
        return n
    x = 1 << ((n.bit_length() + 1) // 2)
    while True:
        y = (x + n // x) // 2
        if y >= x:
            return x
        x = y


def fnv1a64(data):
    h = 0xCBF29CE484222325
    for byte in data:
        h = ((h ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


def xorshift32(state):
    state ^= (state << 13) & 0xFFFFFFFF
    state ^= state >> 17
    state ^= (state << 5) & 0xFFFFFFFF
    return state


def load():
    wp = [tuple(int(v) for v in line.split()) for line in (HERE / "waypoints.txt").read_text().splitlines()]
    sin = [int(line) for line in (HERE / "sin1024.txt").read_text().splitlines()]
    inputs = []
    for line in (HERE / "inputs.txt").read_text().splitlines():
        start, end, action = line.split()
        inputs.append((int(start), int(end), action))
    assert len(wp) == W and len(sin) == 1024
    return wp, sin, inputs


def pairs_n2(n, xs, zs):
    """Every pair i < j: the spec's own statement of phase 2."""
    for i in range(n):
        for j in range(i + 1, n):
            yield i, j


def pairs_grid(n, xs, zs):
    """Every pair i < j closer than NEAR on both axes' cells: those in one cell or two neighbouring ones."""
    cells = {}
    for i in range(n):
        cells.setdefault((xs[i] // NEAR, zs[i] // NEAR), []).append(i)
    for (cx, cz), here in cells.items():
        for a in range(len(here)):
            for b in range(a + 1, len(here)):
                yield here[a], here[b]
        for key in ((cx + 1, cz - 1), (cx + 1, cz), (cx + 1, cz + 1), (cx, cz + 1)):
            there = cells.get(key)
            if there:
                for p in here:
                    for q in there:
                        yield (p, q) if p < q else (q, p)


def simulate(n, ticks, broadphase=pairs_grid, data=None):
    """The checksums as (tick, hex) after every EVERY-th tick and the last."""
    wp, S, inputs = data or load()
    WX, WZ, WNX, WNZ, WH = (list(c) for c in zip(*wp))
    xs, zs, hs, sp, tg, lap, st, top = ([0] * n for _ in range(8))
    rng = SEED
    for i in range(n):
        w = (i * 7) % W
        off = ((i % 5) - 2) * 1500
        xs[i] = WX[w] + (WNX[w] * off >> 16)
        zs[i] = WZ[w] + (WNZ[w] * off >> 16)
        hs[i], tg[i] = WH[w], (w + 1) % W
        rng = xorshift32(rng)
        top[i] = 900 + rng % 200
    near2, bump2, reach2 = NEAR * NEAR, BUMP * BUMP, 8000 * 8000
    sums = []
    for t in range(ticks):
        active = {action for start, end, action in inputs if start <= t < end}
        left, right, brake, kick = ("LEFT" in active, "RIGHT" in active, "BRAKE" in active, "KICK" in active)

        # Phase 1: each rider in turn.
        for i in range(n):
            h, x, z, target = hs[i], xs[i], zs[i], tg[i]
            if i == 0 and left:
                h += 400
            elif i == 0 and right:
                h -= 400
            else:
                a = h >> 6
                cross = (S[(a + 256) & 1023] * (WZ[target] - z) - S[a & 1023] * (WX[target] - x)) >> 16
                h += 400 if cross > 200 else (-400 if cross < -200 else 0)
            h &= 0xFFFF
            speed = sp[i]
            if st[i] > 0:
                st[i] -= 1
                speed = speed * 7 // 8
            elif i == 0 and brake:
                speed = max(speed - 40, 0)
            else:
                speed = min(speed + 12, top[i])
            a = h >> 6
            x += S[(a + 256) & 1023] * speed >> 16
            z += S[a & 1023] * speed >> 16
            tx, tz = WX[target], WZ[target]
            lat = ((x - tx) * WNX[target] + (z - tz) * WNZ[target]) >> 16
            if abs(lat) > 5000:
                speed = speed * 15 // 16
            if (tx - x) ** 2 + (tz - z) ** 2 < reach2:
                target = (target + 1) % W
                lap[i] += target == 0
            hs[i], xs[i], zs[i], tg[i], sp[i] = h, x, z, target, speed

        # Phase 2: from the positions phase 1 left, which nothing below changes until every pair is seen.
        px, pz, bumped = [0] * n, [0] * n, [False] * n
        stun_tick, turn = t % 30 == 0, t // 30
        for i, j in broadphase(n, xs, zs):
            dx, dz = xs[j] - xs[i], zs[j] - zs[i]
            d2 = dx * dx + dz * dz
            if d2 >= near2:
                continue
            if d2 < bump2:
                bumped[i] = bumped[j] = True
                if d2 == 0:
                    px[i] -= 600
                    px[j] += 600
                else:
                    d = isqrt(d2)
                    p = (BUMP - d) // 2
                    ox = abs(dx) * p // d
                    oz = abs(dz) * p // d
                    if dx < 0:
                        ox = -ox
                    if dz < 0:
                        oz = -oz
                    px[i] -= ox
                    pz[i] -= oz
                    px[j] += ox
                    pz[j] += oz
            if stun_tick and (i + j + turn) % 7 == 0:
                st[j] = 45
            if kick and i == 0:
                st[j] = 45
        for i in range(n):
            xs[i] += px[i]
            zs[i] += pz[i]
            if bumped[i]:
                sp[i] = sp[i] * 31 // 32

        if (t + 1) % EVERY == 0 or t == ticks - 1:
            fields = struct.pack(f"<{7 * n}i", *(v for i in range(n) for v in (xs[i], zs[i], hs[i], sp[i], tg[i], lap[i], st[i])))
            sums.append((t + 1, f"{fnv1a64(fields):016x}"))
    return sums


def lines(n, ticks, broadphase=pairs_grid):
    return [f"case {n} {ticks}"] + [f"checksum {tick} {h}" for tick, h in simulate(n, ticks, broadphase)]


def expected(path):
    """expected.txt's lines, by case."""
    cases, current = {}, None
    for line in path.read_text().splitlines():
        if line.startswith("case "):
            current = int(line.split()[1])
            cases[current] = []
        cases[current].append(line)
    return cases


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--cases", default=",".join(map(str, CASES)), help="rider counts, comma-separated")
    parser.add_argument("--ticks", type=int, default=TICKS)
    parser.add_argument("--n2", action="store_true", help="check every pair instead of using the grid")
    parser.add_argument("--check", action="store_true", help="compare with expected.txt instead of printing")
    args = parser.parse_args()
    broadphase = pairs_n2 if args.n2 else pairs_grid
    want = expected(HERE / "expected.txt") if args.check else {}
    failed = False
    for n in (int(c) for c in args.cases.split(",")):
        got = lines(n, args.ticks, broadphase)
        if not args.check:
            print("\n".join(got), flush=True)
        elif got == want.get(n):
            print(f"case {n}: {len(got) - 1} checksums match expected.txt")
        else:
            failed = True
            print(f"case {n}: differs from expected.txt\n  expected {want.get(n)}\n  got      {got}", file=sys.stderr)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
