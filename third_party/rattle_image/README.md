# rattle-image

Source: https://github.com/Zulut30/rattle-image, `codecs/src/png.rt` at commit
`59852df6c4b823ec94b6bfaf487216107cc77c73`. Copyright (c) 2026 Rattle Image contributors, licensed under the MIT
License (`LICENSE` here, the same text as the repository's `LICENSE`).

## png

Adapted into `engine/assets/png/src/lib.rt`:

| rattle-image | mimesis |
|---|---|
| `decode`'s chunk walk: signature, length and CRC of each chunk, `IHDR` first, contiguous `IDAT`, `IEND` last | `decode_png` |
| `word` | `word`, reading 0 past the end |
| `predict` | `predict`, unchanged but for the average filter's `u32` |
| `rows`: inflate through upstream `zip::decompress` into a buffer of exactly `h · (1 + row bytes)`, then unfilter | `pixels` |

rattle-image proves only memory safety and decodes 8-bit grey, RGB and RGBA. The adapted decoder is `#[total]` and
proves `length t.pixels ≡ t.width * t.height * 4` on `Ok t`. It adds palettes at 1, 2, 4 and 8 bits, grey with alpha,
`tRNS`, RGBA8 output, a 2048-pixel limit and asset_pack's PNG codes. The encoder, optimizer and recompressor are left
out. The adapted file keeps rattle-image's copyright and SPDX lines and adds `Modified by Hopline Private Limited`.
