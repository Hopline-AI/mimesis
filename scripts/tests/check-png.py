#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

"""Decodes the PNG that //engine/pngenc/pattern writes and compares it with the pattern.

Usage: check-png.py FILE. Checks the signature, every chunk's CRC-32 and the IHDR fields, inflates the IDAT data
with zlib (which checks Adler-32 and the stored blocks), undoes the per-row filter byte, and compares the pixels with
the pattern in engine/pngenc/pattern/src/main.rt. Exits 0 when they match and 1 with the first difference otherwise.
"""

import struct
import sys
import zlib

W, H = 300, 200


def pattern():
    out = bytearray()
    for y in range(H):
        for x in range(W):
            out += bytes((x & 255, y & 255, (x + 2 * y) & 255, 255 - (x & 127)))
    return bytes(out)


def fail(message):
    print(f"check-png: {message}", file=sys.stderr)
    sys.exit(1)


def chunks(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        fail("bad signature")
    at = 8
    while at < len(data):
        if at + 12 > len(data):
            fail(f"truncated chunk at byte {at}")
        (length,) = struct.unpack(">I", data[at:at + 4])
        kind = data[at + 4:at + 8]
        body = data[at + 8:at + 8 + length]
        (crc,) = struct.unpack(">I", data[at + 8 + length:at + 12 + length])
        if len(body) != length:
            fail(f"chunk {kind!r} runs past the end")
        if zlib.crc32(kind + body) != crc:
            fail(f"chunk {kind!r} has a bad CRC")
        yield kind, body
        at += 12 + length


def main():
    data = open(sys.argv[1], "rb").read()
    found = list(chunks(data))
    kinds = [kind for kind, _ in found]
    if kinds[0] != b"IHDR" or kinds[-1] != b"IEND" or b"IDAT" not in kinds:
        fail(f"chunks are {kinds}")
    w, h, depth, colour, method, filtering, interlace = struct.unpack(">IIBBBBB", found[0][1])
    if (w, h, depth, colour, method, filtering, interlace) != (W, H, 8, 6, 0, 0, 0):
        fail(f"IHDR is {w}x{h}, depth {depth}, colour type {colour}, {method} {filtering} {interlace}")
    raw = zlib.decompress(b"".join(body for kind, body in found if kind == b"IDAT"))
    stride = W * 4
    if len(raw) != H * (stride + 1):
        fail(f"{len(raw)} bytes of image data, wanted {H * (stride + 1)}")
    pixels = bytearray()
    for y in range(H):
        row = raw[y * (stride + 1):(y + 1) * (stride + 1)]
        if row[0] != 0:
            fail(f"row {y} has filter type {row[0]}")
        pixels += row[1:]
    expected = pattern()
    if pixels != expected:
        at = next(i for i in range(len(expected)) if pixels[i] != expected[i])
        fail(f"pixel ({at // 4 % W}, {at // 4 // W}) channel {at % 4} is {pixels[at]}, wanted {expected[at]}")
    print(f"check-png: {W}x{H} RGBA decodes and matches the pattern")


main()
