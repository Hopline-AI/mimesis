#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Writes src/tests/mat_ref.rt: inputs for engine/lanes's matrices and conversion, and their f64 results, as f32 bits.

src/tests.rt runs the same inputs through the lanes and allows a relative error of 1e-5 against each result. Every
reference formula is first checked here against the convention it encodes (right-handed, depth 0 to 1, NDC y up), so
a sign error can't hide in both the formula and the code. Run it from the repository root."""

import math
import pathlib
import random
import struct

OUT = pathlib.Path("engine/lanes/src/tests/mat_ref.rt")
rng = random.Random(71)


def f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def draw(lo, hi):
    return f32(rng.uniform(lo, hi))


# A matrix is four columns of four rows.
def mul(a, b):
    return [[sum(a[k][r] * b[c][k] for k in range(4)) for r in range(4)] for c in range(4)]


def apply(m, p):
    return [sum(m[k][r] * p[k] for k in range(4)) for r in range(4)]


def bound(m, p):
    """The largest sum of absolute terms in a row of m·p: rounding error scales with it."""
    return max(sum(abs(m[k][r] * p[k]) for k in range(4)) for r in range(4))


def perspective(cot, aspect, near, far):
    return [
        [cot / aspect, 0, 0, 0],
        [0, cot, 0, 0],
        [0, 0, far / (near - far), -1],
        [0, 0, near * far / (near - far), 0],
    ]


def orthographic(left, right, bottom, top, near, far):
    return [
        [2 / (right - left), 0, 0, 0],
        [0, 2 / (top - bottom), 0, 0],
        [0, 0, 1 / (near - far), 0],
        [(left + right) / (left - right), (bottom + top) / (bottom - top), near / (near - far), 1],
    ]


def sub(a, b):
    return [a[i] - b[i] for i in range(3)]


def dot(a, b):
    return sum(a[i] * b[i] for i in range(3))


def cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def unit(a):
    n = math.sqrt(dot(a, a))
    return [x / n for x in a]


def look_at(eye, target, up):
    f = unit(sub(target, eye))
    s = unit(cross(f, up))
    u = cross(s, f)
    return [
        [s[0], u[0], -f[0], 0],
        [s[1], u[1], -f[1], 0],
        [s[2], u[2], -f[2], 0],
        [-dot(s, eye), -dot(u, eye), dot(f, eye), 1],
    ]


def near(a, b):
    return abs(a - b) <= 1e-9 * max(1.0, abs(b))


def check_perspective(cot, aspect, n, f):
    m = perspective(cot, aspect, n, f)
    at_near, at_far = apply(m, [0, 0, -n, 1]), apply(m, [0, 0, -f, 1])
    assert near(at_near[2] / at_near[3], 0) and near(at_far[2] / at_far[3], 1), "depth 0 at near, 1 at far"
    above, right = apply(m, [0, 1, -n, 1]), apply(m, [1, 0, -n, 1])
    assert above[3] > 0 and above[1] > 0 and right[0] > 0, "in front has w > 0; up is +y, right is +x"
    return m


def check_orthographic(*box):
    left, right, bottom, top, n, f = box
    m = orthographic(*box)
    low, high = apply(m, [left, bottom, -n, 1]), apply(m, [right, top, -f, 1])
    assert all(near(a, b) for a, b in zip(low, [-1, -1, 0, 1])) and all(near(a, b) for a, b in zip(high, [1, 1, 1, 1]))
    return m


def check_look_at(eye, target, up):
    m = look_at(eye, target, up)
    assert all(near(a, b) for a, b in zip(apply(m, eye + [1]), [0, 0, 0, 1])), "the eye is the origin"
    seen = apply(m, target + [1])
    assert near(seen[0], 0) and near(seen[1], 0) and near(seen[2], -math.dist(eye, target)), "it looks down -z"
    assert apply(m, [eye[i] + up[i] for i in range(3)] + [1])[1] > 0, "up is +y"
    return m


def matrix(lo, hi):
    return [[draw(lo, hi) for _ in range(4)] for _ in range(4)]


def rounded(m):
    return [[f32(x) for x in col] for col in m]


def flat(m):
    return [x for col in m for x in col]


tables = []


def table(name, doc, cases, per_case, values):
    assert len(values) == cases * per_case
    tables.append((name, doc, cases, values))


# mul: a, b, a·b. Products whose result is far smaller than its terms are redrawn: they test cancellation, not mul.
values = []
for _ in range(8):
    while True:
        a, b = matrix(-4, 4), matrix(-4, 4)
        c = mul(a, b)
        terms = max(sum(abs(a[k][r] * b[j][k]) for k in range(4)) for j in range(4) for r in range(4))
        if max(abs(x) for x in flat(c)) * 20 >= terms:
            break
    values += [bits(x) for x in flat(a) + flat(b) + flat(c)]
table("MUL", "a, b and a·b, column by column", 8, 48, values)

# transform_points: m, then the x, y and z of eight points, then their clip x, y, z and w. Case 0 is a camera.
values = []
for case in range(4):
    if case == 0:
        camera = check_look_at([f32(12), f32(7), f32(30)], [f32(0), f32(1), f32(0)], [0.0, 1.0, 0.0])
        lens = check_perspective(f32(1 / math.tan(math.radians(35))), f32(16 / 9), f32(0.1), f32(500))
        m = rounded(mul(lens, camera))
    else:
        m = matrix(-4, 4)
    points = []
    for _ in range(8):
        while True:
            p = [draw(-100, 100), draw(-100, 100), draw(-100, 100), 1.0]
            if max(abs(x) for x in apply(m, p)) * 20 >= bound(m, p):
                break
        points.append(p)
    clip = [apply(m, p) for p in points]
    values += [bits(x) for x in flat(m)]
    values += [bits(p[axis]) for axis in range(3) for p in points]
    values += [bits(c[axis]) for axis in range(4) for c in clip]
table("TRANSFORM", "m, the x, y and z of eight points, and their clip x, y, z and w", 4, 72, values)

# perspective: cot_half_fovy, aspect, near, far, then the matrix.
lenses = [
    (1 / math.tan(math.radians(30)), 16 / 9, 0.1, 1000),
    (1, 1, 1, 100),
    (2.414, 4 / 3, 0.5, 50),
    (0.5, 21 / 9, 0.01, 10000),
]
for _ in range(4):
    n = rng.uniform(0.01, 1)
    lenses.append((rng.uniform(0.3, 4), rng.uniform(0.5, 3), n, n * rng.uniform(10, 10000)))
values = []
for lens in lenses:
    lens = [f32(x) for x in lens]
    values += [bits(x) for x in lens + flat(check_perspective(*lens))]
table("PERSPECTIVE", "cot_half_fovy, aspect, near and far, then the matrix", 8, 20, values)

# orthographic: left, right, bottom, top, near, far, then the matrix.
boxes = [(0, 1280, 0, 720, -1, 1), (-10, 10, -5, 5, 0.1, 100)]
boxes += [(draw(-100, -1), draw(1, 100), draw(-100, -1), draw(1, 100), draw(0.01, 1), draw(10, 1000)) for _ in range(2)]
values = []
for box in boxes:
    box = [f32(x) for x in box]
    values += [bits(x) for x in box + flat(check_orthographic(*box))]
table("ORTHO", "left, right, bottom, top, near and far, then the matrix", 4, 22, values)

# look_at: eye, target, up, then the matrix. Four cases look with +y up, two with a tilted up.
values = []
for case in range(6):
    while True:
        eye = [draw(-50, 50) for _ in range(3)]
        target = [draw(-50, 50) for _ in range(3)]
        up = [0.0, 1.0, 0.0] if case < 4 else [draw(-1, 1) for _ in range(3)]
        if math.dist(eye, target) >= 1 and dot(up, up) > 0.25:
            side = cross(unit(sub(target, eye)), unit(up))
            if math.sqrt(dot(side, side)) >= 0.2:
                break
    values += [bits(x) for x in eye + target + up + flat(check_look_at(eye, target, up))]
table("LOOK_AT", "eye, target and up, then the matrix", 6, 25, values)

# floats_from_fx: raw Q16.16 values and the float nearest each, over 65536 (exact, so compared bit for bit).
raws = [0, 1, -1, 2, 65536, -65536, 98304, 2**31 - 1, -(2**31), 2**24, 2**24 + 1, 2**24 + 3, -(2**24 + 1), 2**30]
raws += [12345678, -12345678]
raws += [rng.randrange(-(2**31), 2**31) for _ in range(48)]

# project_to_screen: m, width and height, the x, y and z of eight points, their pixel x and y, and 1 where in front
# (else 0). Six points of each case are in front, near the view; two are behind the camera. Drawn after FX_RAW's
# values, so the tables above keep theirs.
def check_project(m, eye, target, width, height):
    def pixel(p):
        c = apply(m, p + [1])
        return (c[0] / c[3] + 1) * 0.5 * width, (1 - c[1] / c[3]) * 0.5 * height
    x, y = pixel(target)
    # m is rounded to f32, so the target lands in the middle only to within f32 rounding.
    assert abs(x - width / 2) < 1e-3 and abs(y - height / 2) < 1e-3, "the target is the middle of the screen"
    assert pixel([target[0], target[1] + 1, target[2]])[1] < height / 2, "up is toward the top, y down"
    return pixel


values = []
for case, (width, height) in enumerate([(320, 180), (1280, 720), (640, 480), (256, 224)]):
    eye = [draw(-40, 40), draw(2, 30), draw(-40, 40)]
    target = [draw(-5, 5), draw(0, 3), draw(-5, 5)]
    camera = check_look_at(eye, target, [0.0, 1.0, 0.0])
    cot = f32(1 / math.tan(math.radians(rng.uniform(20, 45))))
    m = rounded(mul(check_perspective(cot, f32(width / height), f32(0.1), f32(500)), camera))
    pixel = check_project(m, eye, target, width, height)
    points = []
    while len(points) < 6:
        p = [draw(-30, 30), draw(-5, 10), draw(-30, 30)]
        c = apply(m, p + [1])
        if c[3] > 1 and abs(c[0]) <= 1.5 * c[3] and abs(c[1]) <= 1.5 * c[3]:
            points.append(p)
    for _ in range(2):
        u = rng.uniform(0.2, 1)
        points.append([f32(eye[i] + (eye[i] - target[i]) * u + rng.uniform(-1, 1)) for i in range(3)])
    clip = [apply(m, p + [1]) for p in points]
    assert all(c[3] > 0 for c in clip[:6]) and all(c[3] < 0 for c in clip[6:]), "six in front, two behind"
    xs, ys = zip(*[pixel(p) if c[3] > 0 else (0.0, 0.0) for p, c in zip(points, clip)])
    values += [bits(x) for x in flat(m)] + [bits(f32(width)), bits(f32(height))]
    values += [bits(p[axis]) for axis in range(3) for p in points]
    values += [bits(f32(x)) for x in xs] + [bits(f32(y)) for y in ys] + [bits(1.0 if c[3] > 0 else 0.0) for c in clip]
table("PROJECT", "m, width, height, eight points, their pixel x and y, and 1 where in front", 4, 66, values)

lines = [
    "// Copyright 2026 Hopline Private Limited",
    "// SPDX-License-Identifier: AGPL-3.0-or-later",
    "",
    "// Generated by engine/lanes/tests/gen_ref.py. Don't edit it by hand.",
    "",
]


def emit(name, kind, items):
    lines.append(f"pub const {name}: [{kind}; {len(items)}] = [")
    for i in range(0, len(items), 8):
        lines.append("    " + " ".join(f"{x}," for x in items[i : i + 8]))
    lines.append("];")


for name, doc, cases, values in tables:
    lines.append(f"/// {cases} cases of {doc}, as f32 bits; results computed in f64 from the inputs.")
    lines.append(f"pub const {name}_CASES: usize = {cases};")
    emit(name, "u32", [f"0x{x:08x}" for x in values])
    lines.append("")
lines.append("/// Raw `Fx` values. The first 16 are also a matrix, column by column, for `from_fixed`.")
emit("FX_RAW", "i32", ["i32::MIN" if x == -(2**31) else str(x) for x in raws])
lines.append("")
lines.append("/// The float nearest each raw value, over 65536, as f32 bits.")
emit("FX_BITS", "u32", [f"0x{bits(f32(float(x)) / 65536):08x}" for x in raws])
OUT.write_text("\n".join(lines) + "\n")
