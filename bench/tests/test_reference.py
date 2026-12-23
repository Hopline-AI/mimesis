# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Checks bench/scene/reference.py: its broadphase, its integer square root and its hash."""

import importlib.util
import math
import random
import unittest
from pathlib import Path

SCENE = Path(__file__).resolve().parent.parent / "scene"
spec = importlib.util.spec_from_file_location("reference", SCENE / "reference.py")
reference = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reference)


class Reference(unittest.TestCase):
    def test_the_grid_finds_the_same_pairs_as_every_pair(self):
        data = reference.load()
        grid = reference.simulate(64, 2000, reference.pairs_grid, data)
        every = reference.simulate(64, 2000, reference.pairs_n2, data)
        self.assertEqual(grid, every)
        self.assertEqual([tick for tick, _ in grid], [1000, 2000])

    def test_isqrt_matches_math_isqrt(self):
        values = list(range(1000)) + [2**63 - 1, 2**64 - 1, (2**32 - 1) ** 2, (2**32 - 1) ** 2 - 1, 1200**2 - 1]
        values += [v for k in range(1, 64) for v in (2**k - 1, 2**k, 2**k + 1, (2**k) ** 2 - 1)]
        draw = random.Random(1)
        values += [draw.randrange(2**64) for _ in range(2000)]
        for n in values:
            self.assertEqual(reference.isqrt(n), math.isqrt(n), n)

    def test_fnv1a64_matches_the_published_vectors(self):
        self.assertEqual(reference.fnv1a64(b""), 0xCBF29CE484222325)
        self.assertEqual(reference.fnv1a64(b"a"), 0xAF63DC4C8601EC8C)
        self.assertEqual(reference.fnv1a64(b"foobar"), 0x85944171F73967E8)

    def test_expected_has_every_case(self):
        cases = reference.expected(SCENE / "expected.txt")
        self.assertEqual(sorted(cases), list(reference.CASES))
        for n, lines in cases.items():
            self.assertEqual(lines[0], f"case {n} 10000")
            self.assertEqual([int(line.split()[1]) for line in lines[1:]], list(range(1000, 10001, 1000)))


if __name__ == "__main__":
    unittest.main()
