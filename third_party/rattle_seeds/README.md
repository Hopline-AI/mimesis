# rattle-seeds

Source: https://github.com/apenugon/rattle-seeds, `slab_pool/src/lib.rt`, `crc32/src/lib.rt` and `sha256/` at commit
`93962b78623c50eece71e7803cc2682968bd0d36`. Copyright 2026 maraca contributors, licensed under the Apache License,
Version 2.0 (`LICENSE` here, the same text as `slab_pool/LICENSE`, `crc32/LICENSE` and `sha256/LICENSE`). At that commit
none of the three crates declares axioms or proof holes.

## slab_pool

Adapted into `engine/ecs/src/entity.rt`:

| slab_pool | mimesis |
|---|---|
| `Handle { index, generation }` | `Entity { index, generation }` |
| the generation check of `is_live` and `free` | `Entities::is_alive` and `Entities::despawn` |
| `free` bumping the slot's generation, wrapping | `Entities::despawn` |

slab_pool's intrusive free list reuses the most recently freed slot. `Entities` keeps its free slots in descending
order and reuses the lowest, as specs/0005-ecs-scene.md asks, and proves its own invariant over them. The adapted file
keeps slab_pool's copyright and SPDX lines and adds `Modified by Hopline Private Limited`.

## crc32

Ported into `engine/fixed/src/crc32.rt`: the table `T0` and the table step (`step1`, renamed `step`), with a plain
loop over the bytes. The Slicing-by-16 tables `T1` to `T15`, `step16` and the streaming API are left out, and so is
the AnTT proof that the table step equals the bit-by-bit definition; engine/fixed's tests check every `T0` entry
against that definition instead. The ported file keeps crc32's copyright and SPDX lines and adds
`Modified by Hopline Private Limited`.

## sha256

Copied unchanged into `engine/assets/pack/sha256/`: `src/lib.rt`, `specs/Lib.antt`, `proofs/Lib.antt` and
`proofs/Invariants.antt`, with a mimesis `BUILD.bazel` beside them. It builds as its own crate, `sha256`, so that
`asset_pack` stays under AnTT's step limit; `asset_pack::content_key` streams its inputs through `Sha256` and keeps the
first 16 bytes of the digest (specs/0009-assets-schema.md, "Pack format"). Every function keeps its upstream contract
tying it to the FIPS 180-4 spec in `specs/Lib.antt`, and its six tests run as `//engine/assets/pack/sha256:tests`.
