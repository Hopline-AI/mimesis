# plumb

Source: https://github.com/smol-hu/plumb, `core/src/lib.rt` at commit
`913954705ff3156592a72214dfdc3a699df80759`. Copyright 2026 plumb contributors, licensed under the Apache License,
Version 2.0 (`LICENSE` here).

Adapted into `engine/fixed/src/fx.rt`:

| plumb | mimesis |
|---|---|
| `clamp_i64` | `Fx::clamp` |
| the round-to-nearest multiply of `fp_mul` | `Fx::mul`, `Fx::mul_sat` and `Fx::lerp` |

The adapted file keeps plumb's copyright and SPDX lines and adds `Modified by Hopline Private Limited`. Later
issues port `isqrt_u64` and the sine table from the same file (specs/0004-math.md).
