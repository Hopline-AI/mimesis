#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Writes ../src/import_vectors_1.txt and _2.txt: 2,000 strings and what fx_import and fxw_import give for each.

Each line is the string, a tab, the Fx result and a tab, the Fxw result. A result is the raw value, `range` or
`number`. The raw value is the exact value times 2^16 or 2^32, rounded to the nearest integer with halves away
from zero, computed with fractions.Fraction. `--check` fails if a file differs from what this writes. There are two
files of 1,000 lines, since Rattle can't prove a string of more than 65,536 bytes, and the test includes each.
"""

import argparse
import random
import re
import sys
from fractions import Fraction
from pathlib import Path

# In src/, since include_str! reads only files under the crate root's folder.
SRC = Path(__file__).parent.parent / "src"
COUNT = 2000
PARTS = 2
LIMIT = 65536
GRAMMAR = re.compile(r"[+-]?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?\Z")


def expect(s, bits, width):
    """What the reader with `bits` fraction bits in a `width`-bit integer gives for `s`."""
    m = GRAMMAR.match(s)
    if not m:
        return "number"
    if m.group(2) and abs(int(m.group(2)[1:])) > 400:
        return "range"
    v = Fraction(s)
    q = (abs(v) * 2**bits * 2 + 1) // 2
    neg = v < 0
    if q > (2 ** (width - 1) if neg else 2 ** (width - 1) - 1):
        return "range"
    return str(-q if neg and q else q)


def exact(v):
    """`v`, a fraction whose denominator divides a power of 10, as a plain decimal."""
    neg = v < 0
    v = abs(v)
    digits = 0
    while v.denominator != 1:
        v *= 10
        digits += 1
    text = str(v.numerator).rjust(digits + 1, "0")
    if digits:
        text = text[:-digits] + "." + text[-digits:]
    return ("-" if neg else "") + text


def signed(r, text):
    return r.choice(["", "", "-", "+"]) + text


def plain(r):
    whole = r.choice([r.randrange(10), r.randrange(40000), r.randrange(3 * 10**9)])
    if r.random() < 0.2:
        return signed(r, str(whole))
    return signed(r, f"{whole}.{r.randrange(10 ** r.randint(1, 24)):0{r.randint(1, 24)}d}")


def exporter(r):
    x = r.uniform(-1, 1) * 10.0 ** r.randint(-14, 11)
    return r.choice([repr(x), f"{x:.9g}", f"{x:.17g}", f"{x:.6e}", f"{x:.17E}"])


def tie(r):
    bits = r.choice([16, 32])
    n = r.randrange(-(2**31) if bits == 16 else -(2**63), 2**31 if bits == 16 else 2**63)
    v = Fraction(2 * n + 1, 2 ** (bits + 1))
    nudge = r.choice([0, 0, 1, -1])
    if nudge:
        v += nudge * Fraction(1, 10 ** r.randint(40, 70))
    text = exact(v)
    if r.random() < 0.3:
        text = (text if "." in text else text + ".") + "0" * r.randint(1, 100)
    if r.random() < 0.2:
        sign = "-" if text.startswith("-") else ""
        text = sign + "0" * r.randint(1, 40) + text[len(sign):]
    return text


def long_digits(r):
    count = r.randint(45, 160)
    body = str(r.randrange(1, 10)) + "".join(r.choice("0123456789") for _ in range(count - 1))
    if r.random() < 0.3:
        body = body[: r.randint(1, 60)] + "0" * r.randint(0, 120) + r.choice("0123456789")
    point = r.randint(1, len(body))
    text = body[:point] + ("." + body[point:] if point < len(body) else "")
    if r.random() < 0.5:
        text += r.choice("eE") + r.choice(["", "+", "-"]) + str(r.randint(0, 720))
    return signed(r, text)


def edge(r):
    bits, width = r.choice([(16, 32), (32, 64)])
    limit = Fraction(2 ** (width - 1), 2**bits)
    ulp = Fraction(1, 2**bits)
    v = r.choice([limit, -limit, limit - ulp, -limit - ulp / 2, limit - ulp / 2, -limit - ulp * Fraction(49, 100)])
    v += r.choice([0, 0, 1, -1]) * Fraction(1, 10 ** r.randint(8, 60))
    return exact(v)


def tiny(r):
    bits = r.choice([16, 32])
    v = Fraction(r.choice([1, 1, 2, 3]), 2 ** (bits + 1)) * Fraction(r.randint(90, 110), 100)
    if r.random() < 0.3:
        return signed(r, f"{r.randint(1, 9)}.{r.randrange(10**6):06d}e-{r.randint(11, 400)}")
    return exact(-v if r.random() < 0.5 else v)


def exponent(r):
    mantissa = r.choice(["0", "0.000", "1", "9.99", "4.371138828673793", "1" + "0" * r.randint(0, 30)])
    e = r.choice([400, 401, 399, 1000, r.randint(0, 420)])
    sign = r.choice(["", "+", "-", "-"])
    pad = "0" * r.choice([0, 0, 2])
    return signed(r, f"{mantissa}{r.choice('eE')}{sign}{pad}{e}")


MALFORMED = [".5", "5.", "-.5", "+", "-", "1e", "1e+", "1E-", "--1", "+-1", "1.2.3", "abc", "1 ", " 1", "0x10", "inf",
             "-inf", "nan", "NaN", "1_000", "1e5.5", "1.e5", "e5", "1ee5", "1e+-5", "１", "1,5", "1.5f", "0b1", "+.1"]


def malformed(r):
    if r.random() < 0.5:
        return r.choice(MALFORMED)
    good = plain(r)
    at = r.randrange(len(good) + 1)
    return good[:at] + r.choice(["x", ".", "e", "+", "-", "/", ":"]) + good[at:]


KINDS = [(plain, 400), (exporter, 400), (tie, 300), (long_digits, 200), (edge, 150), (tiny, 150), (exponent, 100),
         (malformed, 300)]


def vectors():
    r = random.Random(197)
    fixed = ["0", "-0", "+0", "0.7071067690849304", "-4.371138828673793e-08", "32767.99998", "32767.999992",
             "-32768", "-32768.000007", "2147483647.9999999998", "-2147483648.0000000001", "1e-400", "1e400", "1e401",
             "0.0000076293945312", "0.0000076293945313", "-0.00000762939453125", "1.16415321826934814453125e-10",
             "1e5", "5E+6", "1e9", "2.147483647e9", "21474836e2", "-2e9", "-2147483648e0", "2147483648e0", "9e9",
             "1e10", "12345678901234567890123456789012345678901234567890123456789e-55",
             "-98765432109876543210987654321098765432109876543210987654321098765e-60",
             "100000000000000000000000000000000000000000000000000000000000000000000000000000000001e-80",
             "000000000000000000000000000000000000000000000.0000076293945312500000001"]
    strings = fixed[:]
    for kind, count in KINDS:
        strings += [kind(r) for _ in range(count)]
    strings = strings[:COUNT]
    assert len(strings) == COUNT and all("\t" not in s and "\n" not in s and s for s in strings)
    r.shuffle(strings)
    files = {}
    per = COUNT // PARTS
    for k in range(PARTS):
        lines = ["# Generated by gen_import_vectors.py: string, Fx raw value, Fxw raw value. Don't edit."]
        lines += [f"{s}\t{expect(s, 16, 32)}\t{expect(s, 32, 64)}" for s in strings[k * per:(k + 1) * per]]
        text = "\n".join(lines) + "\n"
        assert len(text.encode("utf-8")) <= LIMIT, f"part {k + 1} is {len(text.encode('utf-8'))} bytes"
        files[SRC / f"import_vectors_{k + 1}.txt"] = text
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="fail if import_vectors.txt is out of date")
    files = vectors()
    check = parser.parse_args().check
    for path, text in files.items():
        if not check:
            path.write_text(text, encoding="utf-8")
        elif not path.exists() or path.read_text(encoding="utf-8") != text:
            sys.exit(f"{path} is out of date: run {Path(__file__).name}")


if __name__ == "__main__":
    main()
