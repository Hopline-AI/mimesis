# The racer slice

The work every engine in the comparison does, as text files that need no mimesis toolchain. [specs/0012-benchmarks.md](../../specs/0012-benchmarks.md#the-racer-slice) defines the simulation; this folder holds its inputs, its canonical implementation and its answers.

| File | What it is |
|---|---|
| `track.txt` | `width_mm` and 16 control points of a closed loop, in millimetres |
| `gen_track.py` | Makes the next four files from `track.txt`, with floats and `floor(v + 0.5)` rounding |
| `waypoints.txt` | 512 points 6.83 m apart along the 3.496 km loop: `x_mm z_mm nx_q16 nz_q16 heading` |
| `sin1024.txt` | `floor(sin(2πi/1024) · 65536 + 0.5)` for i in 0 to 1023 |
| `track_mesh.obj`, `bike.obj` | The road with 2 m kerbs (3,072 triangles), and a box bike with its rider (196 triangles), in metres, y up |
| `inputs.txt` | Rider 0's actions: `FROM TO ACTION`, active for FROM ≤ t < TO |
| `reference.py` | The simulation, Python 3 standard library only |
| `expected.txt` | The checksums `reference.py` prints for N = 8, 64, 512, 2048 and 10,240 over 10,000 ticks |

## Conventions a port must match

The spec leaves these open; `reference.py` settles them.

- A checksum line is printed once a multiple of 1,000 ticks has run, and after the last tick: `checksum 1000 …` follows the tick numbered t = 999. With T = 10,000 the last line is `checksum 10000`.
- The hash is 16 lowercase hex digits.
- `rng()` steps xorshift32 and returns the new state; each rider takes one draw at start-up, in index order.
- In a pair, `i` is the lower index. The stun rules set `stun[j]` and the kick rule needs `i == 0`.
- The left normal of a direction (dx, dz) is (dz, −dx), with y up. `heading` is `atan2(dz, dx)` in 65,536ths of a turn.

## Commands

```sh
python3 reference.py --check --cases 8,64   # the gate's quick check, under a second
python3 reference.py --check                # every case: about 5 minutes, 4 of them for N = 10,240
python3 gen_track.py --check                # waypoints.txt and sin1024.txt are what track.txt makes
```

After changing `track.txt`, `inputs.txt` or the simulation, run `python3 gen_track.py`, then `python3 reference.py > expected.txt`.

`inputs.txt` holds its kicks at ticks when rider 0 is within 1.5 m of another rider in the 64-rider case, so a port that gets the kick rule wrong fails the quick check.
