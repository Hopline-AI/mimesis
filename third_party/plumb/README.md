# plumb

Source: https://github.com/smol-hu/plumb, `core/src/lib.rt` at commit
`913954705ff3156592a72214dfdc3a699df80759`. Copyright 2026 plumb contributors, licensed under the Apache License,
Version 2.0 (`LICENSE` here).

Adapted into `engine/fixed/src/`:

| plumb | mimesis |
|---|---|
| `clamp_i64` | `Fx::clamp` in `fx.rt` |
| the round-to-nearest multiply of `fp_mul` | `Fx::mul`, `Fx::mul_sat` and `Fx::lerp` in `fx.rt` |
| `isqrt_u64`, for `n ≤ 2^62 - 1` | `isqrt_u64` in `sqrt.rt`, extended to every `u64` |
| `SIN_LUT`, `sin_quarter_q16`, `sin_q16`, `cos_q16` | `SIN_LUT`, `sin_quarter`, `Angle::sin` and `Angle::cos` in `angle.rt` |
| `wrap_angle` | `Angle`'s `u16`, which wraps by itself |

The adapted files keep plumb's copyright and SPDX lines and add `Modified by Hopline Private Limited`.
