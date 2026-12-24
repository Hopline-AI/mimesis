#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Writes testdata/crafted/ and testdata/expected.txt (run from engine/assets/png; needs Pillow).

Every crafted file breaks one rule of specs/0009's PNG decoder, which its name's code reports, or keeps to one of its
limits. expected.txt gives, for every file in pngsuite/ and crafted/, what pngcheck prints: `ok W H CRC32` with the
CRC-32 of the RGBA8 pixels that Pillow decodes, or the PNG code that the spec's rules give.
"""
import os, struct, zlib
from PIL import Image

SIG = b'\x89PNG\r\n\x1a\n'

def chunk(name, data):
    return struct.pack('>I', len(data)) + name + data + struct.pack('>I', zlib.crc32(name + data))

def ihdr(w, h, depth, colour, interlace=0):
    return chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, depth, colour, 0, 0, interlace))

def rows(w, h, bpp, filt=0):
    return b''.join(bytes([filt]) + bytes((x * 7 + y * 13) % 256 for x in range(w * bpp)) for y in range(h))

def png(*chunks):
    return SIG + b''.join(chunks)

def rgb(w=4, h=4, raw=None, extra=()):
    raw = rows(w, h, 3) if raw is None else raw
    return png(ihdr(w, h, 8, 2), *extra, chunk(b'IDAT', zlib.compress(raw)), chunk(b'IEND', b''))

def crafted():
    good = rgb()
    idat = zlib.compress(rows(4, 4, 3))
    cut = good[:len(good) - 20]
    bad_crc = png(ihdr(4, 4, 8, 2), struct.pack('>I', len(idat)) + b'IDAT' + idat + b'\0\0\0\0', chunk(b'IEND', b''))
    broken = bytearray(idat); broken[5] ^= 0xff
    pal = bytes([255, 0, 0, 0, 255, 0])
    four = b''.join(b'\0' + bytes([0x01, 0x10]) for _ in range(4))
    beyond = b''.join(b'\0' + bytes([0x02, 0x10]) for _ in range(4))
    return {
        'ok-max-width.png': png(ihdr(2048, 1, 8, 6), chunk(b'IDAT', zlib.compress(rows(2048, 1, 4))), chunk(b'IEND', b'')),
        'ok-rgb-key.png': rgb(raw=b''.join(b'\0' + bytes([1, 2, 3, 1, 2, 4, 9, 9, 9, 1, 2, 3]) for _ in range(4)), extra=(chunk(b'tRNS', bytes([0, 1, 0, 2, 0, 3])),)),
        'ok-paeth.png': rgb(raw=rows(4, 4, 3, filt=4)),
        'ok-grey-key.png': png(ihdr(4, 4, 8, 0), chunk(b'tRNS', b'\0\x0d'), chunk(b'IDAT', zlib.compress(rows(4, 4, 1))), chunk(b'IEND', b'')),
        'ok-split-idat.png': png(ihdr(4, 4, 8, 2), chunk(b'IDAT', idat[:7]), chunk(b'IDAT', idat[7:]), chunk(b'IEND', b'')),
        'PNG002-cut.png': cut,
        'PNG002-no-iend.png': good[:-12],
        'PNG002-after-iend.png': good + b'\0',
        'PNG003-idat-crc.png': bad_crc,
        'PNG004-not-first.png': png(chunk(b'tEXt', ihdr(4, 4, 8, 2)[8:21]), ihdr(4, 4, 8, 2), chunk(b'IDAT', idat), chunk(b'IEND', b'')),
        'PNG004-zero-width.png': png(ihdr(0, 4, 8, 2), chunk(b'IDAT', idat), chunk(b'IEND', b'')),
        'PNG004-method.png': png(chunk(b'IHDR', struct.pack('>IIBBBBB', 4, 4, 8, 2, 1, 0, 0)), chunk(b'IDAT', idat), chunk(b'IEND', b'')),
        'PNG007-wide.png': png(ihdr(2049, 1, 8, 2), chunk(b'IDAT', zlib.compress(rows(2049, 1, 3))), chunk(b'IEND', b'')),
        'PNG008-zlib.png': png(ihdr(4, 4, 8, 2), chunk(b'IDAT', bytes(broken)), chunk(b'IEND', b'')),
        'PNG008-short.png': rgb(raw=rows(4, 3, 3)),
        'PNG008-long.png': rgb(raw=rows(4, 5, 3)),
        'PNG008-trailing.png': png(ihdr(4, 4, 8, 2), chunk(b'IDAT', idat + b'\0'), chunk(b'IEND', b'')),
        'PNG008-filter.png': rgb(raw=rows(4, 4, 3, filt=5)),
        'PNG008-split.png': png(ihdr(4, 4, 8, 2), chunk(b'IDAT', idat[:7]), chunk(b'tEXt', b'a\0b'), chunk(b'IDAT', idat[7:]), chunk(b'IEND', b'')),
        'PNG008-no-idat.png': png(ihdr(4, 4, 8, 2), chunk(b'IEND', b'')),
        'PNG009-no-plte.png': png(ihdr(4, 4, 4, 3), chunk(b'IDAT', zlib.compress(four)), chunk(b'IEND', b'')),
        'PNG009-index.png': png(ihdr(4, 4, 4, 3), chunk(b'PLTE', pal), chunk(b'IDAT', zlib.compress(beyond)), chunk(b'IEND', b'')),
        'PNG009-plte-length.png': png(ihdr(4, 4, 4, 3), chunk(b'PLTE', pal + b'\0'), chunk(b'IDAT', zlib.compress(four)), chunk(b'IEND', b'')),
        'PNG009-trns.png': png(ihdr(4, 4, 4, 3), chunk(b'PLTE', pal), chunk(b'tRNS', b'\0\0\0'), chunk(b'IDAT', zlib.compress(four)), chunk(b'IEND', b'')),
        'PNG010-critical.png': rgb(extra=(chunk(b'ABCD', b''),)),
    }

def by_spec(path):
    """The PNG code the spec's rules give a PngSuite file it rejects, or None for one it decodes."""
    b = open(path, 'rb').read()
    if b[:8] != SIG:
        return 'PNG001'
    n, name = struct.unpack('>I4s', b[8:16])
    if zlib.crc32(b[12:16 + n]) != struct.unpack('>I', b[16 + n:20 + n])[0]:
        return 'PNG003'
    w, h, depth, colour, comp, filt, inter = struct.unpack('>IIBBBBB', b[16:29])
    valid = {0: {1, 2, 4, 8, 16}, 2: {8, 16}, 3: {1, 2, 4, 8}, 4: {8, 16}, 6: {8, 16}}
    if name != b'IHDR' or n != 13 or depth not in valid.get(colour, ()) or comp or filt or inter > 1:
        return 'PNG004'
    if depth == 16 or (colour == 0 and depth != 8):
        return 'PNG005'
    if inter:
        return 'PNG006'
    return None

def line(path):
    code = by_spec(path) if 'pngsuite' in path else (os.path.basename(path)[:6] if os.path.basename(path).startswith('PNG') else None)
    if code:
        return code
    im = Image.open(path)
    im.load()
    rgba = im.convert('RGBA')
    return f'ok {rgba.width} {rgba.height} {zlib.crc32(rgba.tobytes()):08x}'

os.makedirs('testdata/crafted', exist_ok=True)
for name, data in crafted().items():
    open(os.path.join('testdata/crafted', name), 'wb').write(data)
lines = []
for d in ('pngsuite', 'crafted'):
    for f in sorted(os.listdir(os.path.join('testdata', d))):
        if f.endswith('.png'):
            lines.append(f'{d}/{f} {line(os.path.join("testdata", d, f))}')
open('testdata/expected.txt', 'w').write('\n'.join(lines) + '\n')
