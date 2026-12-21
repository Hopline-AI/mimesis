# 0012: Benchmarks and engine comparison

- Status: Accepted
- Owner: @Khushiyant
- Epic: #6
- Depends on: 0001, 0003 (only the mimesis port and gate budgets need the toolchain)

## Summary

A fair, reproducible comparison of mimesis against Godot 4, Bevy and raylib (and Unity 6 if its licence and Linux tooling allow; if not, we write down why). Every engine runs the same small "racer slice": one track, N AI riders, a fixed 60 Hz integer simulation whose checksum must match a Python reference, and the same chase-camera scene. The slice and the three third-party ports **do not need the mimesis toolchain**, so they start on day one. A harness in `bench/` measures with hyperfine, `/usr/bin/time -v`, `perf stat` and `taskset` on an x86-64 Linux machine only, writes JSON results, and draws the charts for the showcase. `bench/budgets.toml` turns the vision's targets into checks: the deterministic ones run in the gate, the timing ones on the bench runner.

## Motivation

"Fast and tiny" is a pillar only if it is measured, and a comparison nobody can reproduce or that compares different work will not be believed (docs/comparison/landscape.md §5). The ports must do identical work, proven by matching checksums, and the numbers must come from one pinned bare-metal machine. Budgets make regressions fail a PR instead of a blog post.

## Design

### The racer slice

All engines read the same committed text files in `bench/scene/`:

| File | Contents |
|---|---|
| `track.txt` | `width_mm 10000` and 12–20 `point X_MM Z_MM` control points of a closed loop about 3.5 km long (flat, y = 0) |
| `gen_track.py` | offline only (floats allowed here): Catmull-Rom through the points, sampled to **W = 512** waypoints; writes `waypoints.txt`, `track_mesh.obj`, `sin1024.txt` |
| `waypoints.txt` | W lines `x_mm z_mm nx_q16 nz_q16 heading`: integer position, left normal × 65536, heading in 0..65535 (65536 = one turn) |
| `sin1024.txt` | 1,024 lines, `floor(sin(2π·i/1024) · 65536 + 0.5)` |
| `track_mesh.obj`, `bike.obj` | render geometry: track ribbon with 2 m kerbs; a ~200-triangle box bike with rider |
| `inputs.txt` | `FROM TO ACTION` lines for rider 0, actions `LEFT RIGHT BRAKE KICK`, active for ticks FROM ≤ t < TO |
| `reference.py` | the canonical simulation, Python 3 stdlib only |
| `expected.txt` | `case N T` then `checksum TICK HEX16` lines, produced by `reference.py` for every case |

**Simulation** (all integers; products in i64; `>>` on signed values is arithmetic, i.e. floor; every `/` below has non-negative operands). `sin(a) = S[(a >> 6) & 1023]`, `cos(a) = S[((a >> 6) + 256) & 1023]`. RNG is xorshift32 (`x ^= x << 13; x ^= x >> 17; x ^= x << 5`, on u32), seed `0x2545F491`.

```
init, for i in 0..N:  w = (i * 7) % W; off = ((i % 5) - 2) * 1500
  x = wp[w].x + (wp[w].nx * off >> 16); z = wp[w].z + (wp[w].nz * off >> 16)
  heading = wp[w].heading; speed = 0; target = (w + 1) % W; lap = 0; stun = 0
  max_speed = 900 + rng() % 200                                   # mm per tick
tick t (t = 0, 1, …):
  phase 1, for i ascending:
    in = inputs active at t if i == 0 else none
    if LEFT in in: heading += 400  elif RIGHT in in: heading -= 400
    else: dx = wp[target].x - x; dz = wp[target].z - z
          cross = (cos(heading) * dz - sin(heading) * dx) >> 16
          heading += 400 if cross > 200 else (-400 if cross < -200 else 0)
    heading &= 0xFFFF
    if stun > 0: stun -= 1; speed = speed * 7 / 8
    elif BRAKE in in: speed = max(speed - 40, 0)
    else: speed = min(speed + 12, max_speed)
    x += cos(heading) * speed >> 16; z += sin(heading) * speed >> 16
    lat = ((x - wp[target].x) * wp[target].nx + (z - wp[target].z) * wp[target].nz) >> 16
    if abs(lat) > 5000: speed = speed * 15 / 16
    if (wp[target].x - x)^2 + (wp[target].z - z)^2 < 8000^2: target = (target + 1) % W; lap += (target == 0)
  phase 2, from a snapshot of positions after phase 1, for every pair i < j:
    dx = xj - xi; dz = zj - zi; d2 = dx*dx + dz*dz
    if d2 < 1200^2: mark i and j as "bumped"
                    if d2 == 0: push i by (-600, 0) and j by (+600, 0)
                    else: d = isqrt(d2); p = (1200 - d) / 2
                          px = sgn(dx) * (abs(dx) * p / d); pz = sgn(dz) * (abs(dz) * p / d)
                          push i by (-px, -pz), j by (+px, +pz)
    if d2 < 1500^2 and t % 30 == 0 and (i + j + t / 30) % 7 == 0: stun[j] = 45
    if d2 < 1500^2 and i == 0 and KICK in inputs(t): stun[j] = 45
  apply all pushes; every bumped rider: speed = speed * 31 / 32 (once per tick)
  after ticks 1000, 2000, … and the last: print "checksum <t+1> <hex16>"
checksum = FNV-1a 64 over riders in index order, fields x z heading speed target lap stun, each 4 bytes LE two's complement
```

Phase 2 depends only on the snapshot, so any broadphase (grid, sort-and-sweep, n²) gives the same result; ports choose the idiomatic one. `isqrt` is the floor square root. **Cases**: N ∈ {8, 64, 512, 2048, 10240}, T = 10,000 ticks. N = 10,240 is the workload of the vision's "10k entities in < 1 ms" budget (`sim.tick_10k_entities_us` below); `reference.py` must use its grid broadphase for it, and in the mimesis port each rider is one entity with its own components.

**Render scene** (track R): window 1280×720, scene rendered at 640×360 and upscaled; one sim tick per frame (so every engine does the same work per frame); chase camera on rider 0 at `pos − forward·6 m + up·2.5 m` looking at `pos + forward·4 m`, vertical FOV 60°, near 0.1 m, far 400 m; one directional light `(−0.3, −1, −0.2)` plus ambient; linear fog 150–400 m, colour `#1b1430`; no shadows, no MSAA, no post-processing (mimesis is measured with its retro post off and on, reported as two rows); vsync off, uncapped.

### Engines and ports

`bench/engines/<name>/` each hold the port, `VERSION` (exact engine version and build flags), `build.sh [--clean]` (release build into `out/`, offline after the first fetch) and `run.sh`, with one CLI for all:

```
run.sh --sim    --riders N --ticks T --inputs bench/scene/inputs.txt --tick-log FILE   # track S, headless
run.sh --render --riders N --frames F --frame-log FILE                                 # track R, windowed
run.sh --startup                                                                       # first frame, then exit 0
```

Logs are one integer nanosecond duration per line, measured inside the port around the tick (or frame) with the platform's monotonic clock, kept in a preallocated array and written after the run. stdout must contain the `checksum` lines.

| Engine | Version | Language and idiom | Track S loop |
|---|---|---|---|
| raylib | 6.0, built from the pinned tarball, `-O2` | C99, arrays of structs | plain loop, no window |
| Bevy | 0.20, `--release`, `lto = "thin"`, `strip = true` | Rust, one entity per rider, systems in `FixedUpdate` | `MinimalPlugins` + `ScheduleRunnerPlugin::run_loop(Duration::ZERO)`, `TimeUpdateStrategy::ManualDuration(1/60 s)` so each update is one fixed tick |
| Godot | 4.7.2 stable, export template `release` | GDScript, one manager node over `PackedInt64Array`s, nodes only for rendering | `--headless --fixed-fps 60`, physics ticks 60, sim in `_physics_process` |
| Unity | 6.3 LTS if A-29 says go | C#, struct array in a MonoBehaviour (DOTS optional, separate row) | `-batchmode -nographics`, `FixedUpdate` at 1/60, `Time.captureFramerate = 60` |
| mimesis | the repo at the measured commit | Rattle, ECS from spec 0005 | `mimesis headless` |

Ports use each engine's recommended path, are published, and engine experts are invited to send PRs before results go out. Built-in physics is not used anywhere (landscape §5 "different physics quality").

### Harness

```
bench/run.sh --engine E --track S|R|B [--riders N] [--runs 10] [--out bench/results/<run_id>]
```

- `bench/lib/machine.sh` writes `machine.json` and **refuses** to run when `uname -m` ≠ `x86_64`, under Rosetta (`/proc/sys/fs/binfmt_misc/rosetta` exists or `/proc/cpuinfo` vendor `VirtualApple`), or under any hypervisor (`systemd-detect-virt` ≠ `none`). `--allow-vm` runs anyway and marks results `"publishable": false`; so does a governor other than `performance` (`--allow-noisy`). No Rosetta or Mac numbers are ever published.
- Track S: for each case, 10 runs interleaved across engines, each `taskset -c 2 run.sh --sim …` under `perf stat -x, -e cycles,instructions,cache-misses,branch-misses` and `/usr/bin/time -v`. Ticks 0–499 are discarded. A run whose checksums differ from `expected.txt` is recorded with `checksum_ok: false` and excluded from timing charts. A second pass without `taskset` reports all-cores numbers (Bevy's parallel scheduler is neither penalised nor hidden).
- Track R: 300 warm-up frames, then 3,000 measured; on the runner's real GPU only. Lavapipe frame times are never compared with hardware ones and never charted.
- Track B: `hyperfine --prepare './build.sh --clean' --runs 5 './build.sh'` (cold); a scripted one-constant edit in one file for incremental; mimesis proof-check time with and without the Bazel cache, reported separately; `strip` then `stat -c %s` for the executable (for mimesis: the image is stripped before `rattle link` and the joined file is measured as built, never stripped, since `strip` breaks a joined Rattle program; Rattle's FFI README) and `du -sb` for the shipped folder; `hyperfine --warmup 3 'run.sh --startup'` warm, and cold after `echo 3 > /proc/sys/vm/drop_caches` (whole-process numbers for every engine, so the comparison is fair; mimesis also reports `main` → first `plat_gpu_submit` without `plat_init`, and the device and pipeline creation times from `plat_gpu_init_times`, 0008, as separate metrics); `scc` lines of code of the port; unverified lines (C/C++ engines count whole, Rust `cargo geiger` counts, mimesis `scripts/unverified-lines.sh`).

### Results format

One file per (engine, track, case) in `bench/results/<run_id>/`, validated against `bench/schema/result.schema.json`:

```json
{
  "schema": "mimesis-bench/1",
  "run_id": "2027-02-01T10-00Z-benchx86",
  "publishable": true,
  "machine": {"cpu": "…", "arch": "x86_64", "cores": 16, "smt": true, "governor": "performance",
              "turbo": true, "kernel": "…", "ram_gb": 64, "gpu": "…", "gpu_driver": "…", "virt": "none"},
  "engine": {"name": "bevy", "version": "0.20.0", "flags": "release lto=thin strip", "commit": "…"},
  "track": "S",
  "case": {"riders": 512, "ticks": 10000, "pinned_cpu": 2},
  "checksum_ok": true,
  "metrics": {
    "tick_us": {"median": 0.0, "p99": 0.0, "max": 0.0, "runs": 10},
    "cycles": 0, "instructions": 0, "cache_misses": 0, "branch_misses": 0,
    "peak_rss_kb": 0
  }
}
```

Metric names are fixed: S `tick_us`, `cycles`, `instructions`, `cache_misses`, `branch_misses`, `peak_rss_kb`; R `frame_ms`, `peak_rss_kb`; B `cold_build_s`, `incremental_build_s`, `proof_check_cold_s`, `proof_check_warm_s`, `binary_bytes`, `ship_bytes`, `startup_warm_ms`, `startup_cold_ms`, `startup_engine_ms`, `startup_device_ms`, `startup_pipelines_ms` (the last three mimesis only), `engine_heap_peak_kb` (mimesis only, counting allocator), `loc`, `unverified_lines`. Timings are `{median, p99, max, runs}`; counts are integers.

### Charts

`python3 bench/chart.py bench/results/<run_id> --out bench/charts/` (stdlib only) writes one SVG per metric (horizontal bars, median with a p99 whisker, mimesis in dusk gold `#d9a536` (0011 palette index 19), others in muted greys, caption with machine, versions and "prebuilt engine" notes) plus `summary.json` for the showcase. It skips `publishable: false` files and runs with `checksum_ok: false`, and it charts every metric, including those mimesis loses.

### Budgets: `bench/budgets.toml`

```toml
schema = "mimesis-budgets/1"
[[budget]]
id = "binary.racer_bytes"            # joined games/gilt_coast binary, image stripped before `rattle link`, excluding the bundled libSDL3.so.0
max = 2000000
enforce = "gate"
[[budget]]
id = "unverified.native_lines"       # scripts/unverified-lines.sh native_total
max = 3000
enforce = "gate"
[[budget]]
id = "sim.step_allocations"          # allocation-count test over 1,000 ticks (spec 0005)
max = 0
enforce = "gate"
[[budget]]
id = "startup.engine_ms"             # main → first plat_gpu_submit, excluding plat_init (0008 plat_gpu_init_times)
max = 50
enforce = "bench"
[[budget]]
id = "startup.gpu_init_ms"           # SDL_GPU device + pipeline creation; reported, not budgeted
enforce = "report"
[[budget]]
id = "memory.engine_heap_peak_kb"    # counting allocator high-water mark over a 3-lap headless race (deterministic)
max = 32768
enforce = "gate"
[[budget]]
id = "memory.process_rss_kb"         # peak RSS of the windowed race; includes the GPU driver; reported, not budgeted
enforce = "report"
[[budget]]
id = "sim.tick_10k_entities_us"      # track S, N = 10240, mimesis tick_us median
max = 1000
enforce = "bench"
[[budget]]
id = "build.incremental_s"
max = 2.0
enforce = "bench"
```

Optional key `required = true` fails when no measurement exists. `enforce = "report"` entries have no `max`: they are measured and printed (`BUD003`, info) but never fail, for numbers that are mostly not ours, such as the GPU driver's memory and start-up time. `bench/measure-gate.sh` writes `bench/out/measured.json` (`{"schema":"mimesis-measured/1","values":{"<id>": number}}`) from cheap deterministic measurements, including only what exists yet. `python3 bench/check-budgets.py --enforce gate|bench --measured FILE [--budgets FILE]` prints one JSON diagnostic per line (`{"code":"BUD001"|"BUD002"|"BUD003","id":…,"value":…,"max":…,"hint":"raising a budget needs an owner PR"}`) and exits 1 on any exceeded (or required and unmeasured) budget. Codes are registered in `engine/diag/codes.txt` (0009): `BUD001` exceeded (error), `BUD002` unmeasured (warning; error when `required`), `BUD003` within budget (info). `mimesis bench [--suite <name>] [--json]` (0010) runs `measure-gate.sh` plus the suite's extra measurements (`racer`: 0013's budgets) and then `check-budgets.py --enforce gate`, printing the same lines. `scripts/gate.sh` runs both scripts with `--enforce gate`, skipping with a message while `bench/budgets.toml` doesn't exist. The bench workflow runs `--enforce bench` on fresh results. `bench/budgets.toml` is protected (owner PRs only).

### Fairness rules (from landscape.md §5, updated for GPU rendering)

Track S is the headline; R is GPU-vs-GPU on one machine; never put lavapipe and hardware numbers in one chart. Release/shipping builds only. Discard warm-up. Fixed 60 Hz, same tick count, matching checksums. Same simulation in user code, no built-in physics. Interleave engines, report spread, performance governor, note turbo and SMT. Caption that Godot and Unity ship prebuilt engines, so their "cold build" is cheap by construction. Report mimesis proof time separately so build time is not hidden. Note that a Rattle FFI binary carries Rust's std in its image. Publish everything, including rows mimesis loses.

## Verification

- `python3 bench/scene/reference.py --check --cases 8,64` (seconds; run by the gate) reproduces those cases of `expected.txt` exactly. Full regeneration (all cases, minutes, grid broadphase) is run by hand when the scene changes. Generated tables round with `floor(v + 0.5)`, never Python's banker's `round`.
- Every port's `run.sh --sim` output matches `expected.txt` for all cases (`bench/check-port.sh E`).
- `python3 -m unittest discover bench/tests` covers `check-budgets.py`, the result schema validator and `chart.py` on fixtures, with no engine installed.
- Budgets in the gate as above. Nothing here is Rattle code except the mimesis port.

## Non-goals

Unreal (hundreds of MB, Windows-first; not worth the slice); Fyrox, macroquad and Flame; GPU-quality comparisons; benchmarking on Macs, VMs or CI runners for publication; editor features.

## Open questions

- Unity: is batchmode licence activation on Linux possible for Personal without a GUI, and do Unity's terms restrict publishing benchmark results? Spike A-29; if blocked, `bench/engines/unity/WHY-NOT.md` explains and Unity is listed as "not measured".
- The bench machine: Khushiyant's x86 Linux box as a self-hosted runner (A-34). Its CPU becomes part of every caption.

## Issues

| Key | Title | Size | Depends on |
|---|---|---|---|
| A-25 | Racer slice scene files, Python reference (grid broadphase) and expected checksums for N up to 10,240 | M | none |
| A-26 | raylib 6.0 port of the racer slice | M | A-25 |
| A-27 | Bevy 0.20 port of the racer slice | M | A-25 |
| A-28 | Godot 4.7 port of the racer slice | M | A-25 |
| A-29 | Spike: Unity 6 on Linux, licence and terms | M | A-25 |
| A-30 | Harness: `bench/run.sh`, machine checks, measurement, result schema | M | A-25 |
| A-31 | `bench/check-budgets.py` (with `enforce = "report"`), `measure-gate.sh` and gate wiring | S | none |
| A-32 | Owner: commit `bench/budgets.toml` | S | A-31 |
| A-33 | `bench/chart.py` and `summary.json` | S | A-30 |
| A-34 | Owner: x86 bench runner and `bench.yml` | S | A-30 |
| A-35 | mimesis port of the racer slice | L | A-RATTLE-BUILD, A-30 |
| A-36 | First full comparison run and published results | S | A-26, A-27, A-28, A-33, A-34, A-35 |
