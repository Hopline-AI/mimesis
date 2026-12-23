#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Makes the racer slice's track data from track.txt (specs/0012-benchmarks.md, "The racer slice").

Offline only, so floats are allowed here; every value written is rounded with floor(v + 0.5). Writes waypoints.txt
(W = 512 points at equal spacing along a closed Catmull-Rom curve through the control points), sin1024.txt,
track_mesh.obj (the road with 2 m kerbs) and bike.obj, then prints the track's length. With --check it writes
nothing and exits 1 unless waypoints.txt and sin1024.txt would come out byte for byte the same.
"""

import argparse
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
W = 512
KERB_MM = 2000
DENSE = 400  # samples per segment for measuring length


def rnd(v):
    return math.floor(v + 0.5)


def read_track(path):
    width, points = None, []
    for line in path.read_text().splitlines():
        word, *rest = line.split()
        if word == "width_mm":
            width = int(rest[0])
        elif word == "point":
            points.append((int(rest[0]), int(rest[1])))
    if width is None or not 12 <= len(points) <= 20:
        raise ValueError(f"{path}: needs width_mm and 12 to 20 points")
    return width, points


def segment(points, k):
    n = len(points)
    return points[k - 1], points[k], points[(k + 1) % n], points[(k + 2) % n]


def position(p0, p1, p2, p3, t):
    return tuple(
        0.5 * (2 * p1[i] + (p2[i] - p0[i]) * t + (2 * p0[i] - 5 * p1[i] + 4 * p2[i] - p3[i]) * t * t
               + (3 * p1[i] - p0[i] - 3 * p2[i] + p3[i]) * t ** 3)
        for i in range(2)
    )


def tangent(p0, p1, p2, p3, t):
    return tuple(
        0.5 * ((p2[i] - p0[i]) + 2 * (2 * p0[i] - 5 * p1[i] + 4 * p2[i] - p3[i]) * t
               + 3 * (3 * p1[i] - p0[i] - 3 * p2[i] + p3[i]) * t * t)
        for i in range(2)
    )


def waypoints(points):
    """W points at equal arc length, each with its unit direction, and the curve's length in mm."""
    n = len(points)
    dense = [(k, j / DENSE, position(*segment(points, k), j / DENSE)) for k in range(n) for j in range(DENSE)]
    along = [0.0]
    for a, b in zip(dense, dense[1:] + dense[:1]):
        along.append(along[-1] + math.dist(a[2], b[2]))
    length = along[-1]
    out, i = [], 0
    for w in range(W):
        s = w * length / W
        while along[i + 1] < s:
            i += 1
        k, t, _ = dense[i]
        t += (s - along[i]) / (along[i + 1] - along[i]) / DENSE
        p = position(*segment(points, k), t)
        d = tangent(*segment(points, k), t)
        size = math.hypot(*d)
        out.append((p, (d[0] / size, d[1] / size)))
    return out, length


def waypoint_lines(wps):
    """`x_mm z_mm nx_q16 nz_q16 heading`: the left normal of direction (dx, dz) is (dz, -dx), with y up."""
    lines = []
    for (x, z), (dx, dz) in wps:
        heading = rnd(math.atan2(dz, dx) / (2 * math.pi) * 65536) & 0xFFFF
        lines.append(f"{rnd(x)} {rnd(z)} {rnd(dz * 65536)} {rnd(-dx * 65536)} {heading}\n")
    return "".join(lines)


def sin_lines():
    return "".join(f"{rnd(math.sin(2 * math.pi * i / 1024) * 65536)}\n" for i in range(1024))


HEADER = "# Copyright 2026 Hopline Private Limited\n# SPDX-License-Identifier: AGPL-3.0-or-later\n"


def track_obj(wps, width):
    """The road and a kerb on each side, in metres, y up, as triangles."""
    half = width / 2
    across = [-(half + KERB_MM), -half, half, half + KERB_MM]
    lines = [HEADER, "# The racer slice's track: made by gen_track.py from track.txt.\n", "o track\n"]
    for (x, z), (dx, dz) in wps:
        for a in across:  # a > 0 is to the left
            lines.append(f"v {(x + dz * a) / 1000:.3f} 0.000 {(z - dx * a) / 1000:.3f}\n")
    lines.append("vn 0 1 0\n")
    for strip, name in ((0, "kerb"), (1, "road"), (2, "kerb")):
        lines.append(f"g {name}\n")
        for w in range(W):
            a, b = w * 4 + strip + 1, ((w + 1) % W) * 4 + strip + 1
            # Wound counter-clockwise seen from above.
            lines.append(f"f {a}//1 {b + 1}//1 {b}//1\nf {a}//1 {a + 1}//1 {b + 1}//1\n")
    return "".join(lines)


def box(cx, cy, cz, sx, sy, sz):
    """A box's 8 corners and 12 triangles (indices from 0), for bike_obj."""
    v = [(cx + dx * sx / 2, cy + dy * sy / 2, cz + dz * sz / 2) for dx in (-1, 1) for dy in (-1, 1) for dz in (-1, 1)]
    quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    return v, [t for a, b, c, d in quads for t in ((a, b, c), (a, c, d))]


def wheel(cx, cy, radius, width, sides=6):
    """A prism about the x axis, as a box bike's wheel."""
    v = [(cx + s * width / 2, cy + radius * math.cos(2 * math.pi * k / sides), radius * math.sin(2 * math.pi * k / sides))
         for s in (-1, 1) for k in range(sides)]
    tris = []
    for k in range(sides):
        a, b = k, (k + 1) % sides
        tris += [(a, b, sides + b), (a, sides + b, sides + a)]
    for k in range(1, sides - 1):
        tris += [(0, k + 1, k), (sides, sides + k, sides + k + 1)]
    return v, tris


def bike_obj():
    """A box bike with its rider, facing +x, wheels on y = 0: about 200 triangles."""
    parts = [
        ("bike", [wheel(-0.7, 0.33, 0.33, 0.12), wheel(0.7, 0.33, 0.33, 0.12),
                  box(0.0, 0.62, 0.0, 1.1, 0.32, 0.30), box(0.3, 0.86, 0.0, 0.45, 0.16, 0.34),
                  box(-0.35, 0.84, 0.0, 0.55, 0.10, 0.30), box(0.62, 0.70, 0.0, 0.10, 0.62, 0.08),
                  box(0.58, 1.02, 0.0, 0.08, 0.06, 0.70)]),
        ("rider", [box(-0.15, 1.25, 0.0, 0.30, 0.62, 0.40), box(-0.05, 1.72, 0.0, 0.26, 0.28, 0.24),
                   box(0.22, 1.30, 0.26, 0.62, 0.10, 0.10), box(0.22, 1.30, -0.26, 0.62, 0.10, 0.10),
                   box(-0.05, 0.95, 0.20, 0.50, 0.14, 0.14), box(-0.05, 0.95, -0.20, 0.50, 0.14, 0.14),
                   box(0.18, 0.62, 0.22, 0.12, 0.50, 0.12), box(0.18, 0.62, -0.22, 0.12, 0.50, 0.12)]),
    ]
    lines = [HEADER, "# The racer slice's bike and rider: made by gen_track.py.\n", "o bike\n"]
    base = 1
    for name, shapes in parts:
        lines.append(f"g {name}\n")
        for verts, tris in shapes:
            lines += [f"v {x:.3f} {y:.3f} {z:.3f}\n" for x, y, z in verts]
            lines += [f"f {a + base} {b + base} {c + base}\n" for a, b, c in tris]
            base += len(verts)
    return "".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="write nothing; exit 1 if the committed files differ")
    args = parser.parse_args()
    width, points = read_track(HERE / "track.txt")
    wps, length = waypoints(points)
    made = {"waypoints.txt": waypoint_lines(wps), "sin1024.txt": sin_lines()}
    print(f"track length {length / 1e6:.3f} km, {W} waypoints {length / W / 1000:.2f} m apart")
    if args.check:
        stale = [name for name, text in made.items() if (HERE / name).read_text() != text]
        for name in stale:
            print(f"{name} differs from what gen_track.py makes from track.txt", file=sys.stderr)
        return 1 if stale else 0
    made |= {"track_mesh.obj": track_obj(wps, width), "bike.obj": bike_obj()}
    for name, text in made.items():
        (HERE / name).write_text(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
