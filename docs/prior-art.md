# Prior art: open-source Rattle code mimesis can learn from or reuse

Status: research note, written 2026-12-21. Survey of the Rattle ecosystem for graphics, 3D, games,
windowing, input, audio, video, maths, data structures and toolchains.

**How this was done.** We started from the five awesome lists (mikamika06, rattlelang, govard108,
linyiru and rattle-unofficial; together 377 unique repo links), then ran about 100 GitHub repo and
code searches ("rattle renderer", "rattle 3d", "rattle sdl", `XOpenDisplay`/`SDL_CreateWindow`/
`wl_display_connect`/`quaternion`/`rasterize` in `*.rt` files, and so on). Around 100 repos were
cloned shallowly and read as untrusted data. **Nothing was built, run or proof-checked.** In this
note, "proved" means what a project's `BUILD.bazel` and build scripts say (no `proved = False`, no
`unproved = [...]`, no `--unproved`), not a proof we re-checked. Stars and dates are from the GitHub
API on 2026-12-21. Commit hashes are the HEADs we read.

**Context that applies to every row.**
- Rattle was released on 2026-12-17. anthropics/rattle has exactly one commit, `3237c14`, which is
  our `RATTLE_REV`. Every project below is at most four days old, and stars mean little.
- "Targets 3237c14" therefore usually means "uses a sibling upstream checkout through
  `local_path_override`". Almost nobody pins it mechanically.
- Upstream supports only x86-64 Linux. A pure-Rattle program links statically against musl. A
  program with `extern "C"` FFI is linked by the system C compiler into an "image", which may be
  dynamic and may use glibc `.so` files (`rattle/compiler/backend/abi/ffi/README.md`). Each foreign
  contract is an axiom, and no theorem covers the resulting executable.
- Much of the ecosystem is AI-generated. Several READMEs claim far more than their code does, and
  three "Rattle" projects do their real work in Python, C or Rust. These are flagged below.

## TL;DR

- **The pinned stdlib and the upstream examples are the biggest reusable asset**, and they are
  already ours under Apache-2.0. Proved f32/f64 trig/exp/log/sqrt, portable `Simd`, scoped threads,
  fork-join, atomics, leveled `Mutex`, `arena`/`bump` allocators, `core::slot`, `HashMap`,
  xoshiro RNG, plus `examples/zlib` (proved deflate) and `examples/ray_tracer` (proved SIMD lanes,
  BVH, thread banding).
- **Top third-party reuse candidates**, all licence-compatible with AGPL-3.0:
  - Amir-BK/FangEngine (MIT): proved maths, camera, clipping z-buffer rasterizer, skinning, and
    working xcb + Vulkan bindings.
  - Bndrwe/bob (MIT): mesh, CSG, triangle BVH, BSDF path tracer, and PNG/GIF/Y4M/GLB/OBJ/STL
    export.
  - mikamika06/rattle-wasm (Apache-2.0): the browser backend, pinned to our commit.
  - avias8/rpui (Apache-2.0): `rpui_x11`, an FFI-free X11 client.
  - johnpyp/rattle-libs (MIT OR Apache-2.0): an SDL2 window and input host, and image and
    compression codecs.
  - smol-hu/plumb (Apache-2.0): proved Q16.16 fixed point.
  - IndyWH/music-box-tracker (AGPL-3.0): a proved audio mixer.
  - iluebbe/coilson (Apache-2.0): proved JSON for glTF.
- **Nobody has a proved window, a perspective-correct proved rasterizer, audio device output, or a
  generational slot-map.** mimesis has to build those, and the reuse plan below says from what.
- **Licence blockers:**
  - **Custom licences we can't use:**
    - codejunkie99/zerochrome (the Remotion alternative): its MIT variant grants no rights for any
      use "in, by, or for the benefit of Claude models", and mimesis is built with Claude.
    - ngmisl/rattle-toolchain: MITNC.
    - ErikGoldman/Uroko, the only ECS: source-available, games only, no libraries or SDKs.
  - **No licence at all:** andrewframes (the HyperFrames alternative), ratnes, rattleform,
    rattledoc, ThomasParas/qoi, image-rt/rattle-png, jimmychung28/rattle-png, evenstep,
    rattle-ode, rattle-kernels, rattle-rng, OpenGL_in_Rattle, rattle-vulkan and rattle-files. We
    may read these for ideas but must not copy them.
- **Toolchain:** the bootstrap of 3237c14 reproduces across machines. About ten independent
  bootstraps, including two public GitHub Actions logs, report the same `build/rattle` sha256,
  `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0`. We can verify any prebuilt
  by hash, and our own release should be required to match it.

## 1. Ranked table

"AGPL vendoring" means whether we may copy the code into this AGPL-3.0 repo with attribution.
Rank is usefulness to mimesis after licence.

| # | Project | ★ | Licence | AGPL vendoring | Last push | Rattle target | Proof status | Pixels / output | Best reusable pieces |
|---|---|---|---|---|---|---|---|---|---|
| 0 | [anthropics/rattle](https://github.com/anthropics/rattle) stdlib + `examples/` | — | Apache-2.0 | ✅ (already in NOTICE pattern) | 12-17 | is 3237c14 | proved | PPM files (ray tracer) | float elementary fns, `Simd`, threads, arena, zlib, ray-tracer `lanes/`, BVH, thread banding |
| 1 | [Amir-BK/FangEngine](https://github.com/Amir-BK/FangEngine) @d495a4f | 6 | MIT | ✅ | 12-21 | 3237c14 (`RATTLE_REPO`) | engine + software examples proved (automatic memory safety); `fangvk` unproved FFI | CPU raster → stdin/stdout protocol → Node/WebSocket → canvas; or xcb + Vulkan window | `fang/src/{math,render,camera,mesh,anim,skin}.rs`, `fangvk/src/{xcb,window,gpu}.rs` |
| 2 | [Bndrwe/bob](https://github.com/Bndrwe/bob) @cdb2613 | 2612 | MIT | ✅ | 12-21 | unpinned upstream checkout | release `proved = False`; `bob_proved` target claims full safety (not in CI) | files: PNG, GIF, Y4M, GLB, OBJ, STL | `src/export.rt` (deflate, PNG, Y4M, GIF, GLB), `math.rt`, `real.rt`, `mesh.rt`, `csg.rt`, `render.rt` (BVH, BSDF, `par_rows`), `kernel/` |
| 3 | [mikamika06/rattle-wasm](https://github.com/mikamika06/rattle-wasm) @eddf482 | 4 | Apache-2.0 | ✅ | 12-20 | 3237c14 + compiler sha256 in `scripts/pins.sh` | the tool is unverified (differential tests: 643/754 upstream tests) | wasm; RGBA frames on stdout → JS canvas | the whole tool + `host/*.mjs`, `web/play/` |
| 4 | [avias8/rpui](https://github.com/avias8/rpui) @ae40c40 | 9 | Apache-2.0 | ✅ | 12-20 | 3237c14 prebuilt | `--unproved` today, but 0 `unsafe`, no FFI | X11 wire protocol over TCP, PutImage | `crates/rpui_x11/src/lib.rt` (350 lines) |
| 5 | [johnpyp/rattle-libs](https://github.com/johnpyp/rattle-libs) @e5e4f1a | 12 | MIT OR Apache-2.0 (`lib/rune` MIT) | ✅ keep bundled Bun/IJG/libwebp notices | 12-19 | 3237c14 prebuilt, sha256-pinned | 480/493 targets `proved = False` | SDL2 window (dynamic libSDL2) or GLES/EGL | `lib/rune/host/src/sdl/`, `lib/rune/core/src/input.rt`, `lib/media/png` (+APNG), `lib/compression` |
| 6 | [smol-hu/plumb](https://github.com/smol-hu/plumb) @9139547 | 0 | Apache-2.0 | ✅ | 12-20 | upstream checkout | proved, `#[total]`, 102 `ensures`, 0 axioms | none (headless) | Q16.16 helpers, `isqrt_u64`, `sin_q16`/`cos_q16` in `core/src/lib.rt` |
| 7 | [IndyWH/music-box-tracker](https://github.com/IndyWH/music-box-tracker) @a15e2fa | 7 | AGPL-3.0-or-later | ✅ (same licence) | 12-19 | unpinned | core proved with real contracts; Rust GUI separate | Rust egui + cpal front end over a pipe | `core/player/src/{paula,sound,tracks}.rt` (48 kHz mixer) |
| 8 | [gersh/hognose](https://github.com/gersh/hognose) @71269f6 | 0 | Apache-2.0 | ✅ | 12-21 | upstream | proved (total / never_panics), no FFI | pure-Rattle VNC/RFB server | `raster/src/lib.rt`, `image/` decoders, `vnc/src/*.rt` |
| 9 | [iluebbe/coilson](https://github.com/iluebbe/coilson) @7d95ef4 | 0 | Apache-2.0 | ✅ | 12-20 | upstream | proved total against `specs/Read.antt`, `Write.antt` | n/a | `coilson/src/{read,write,number,tree}.rt` |
| 10 | [mikamika06/lanternwold](https://github.com/mikamika06/lanternwold) @a75fd42 | 5 | Apache-2.0 | ✅ | 12-20 | upstream via hiss | `proved = True`, whole program, no FFI | terminal half-blocks (truecolor) | `halfblock/` (input decode, `Clock::pace`, noise), voxel DDA in `wold/src/render.rs`, `cellindex/src/lib.rt` |
| 11 | [0xHayd3n/threert](https://github.com/0xHayd3n/threert) @cb87451 | 0 | MIT | ✅ (but see note) | 12-21 | Rattle subset → **rustc** via `tools/rt2rs` | native last checked `--unproved` | WebGPU/WebGL2 in JS | `crates/math/src/`, `crates/core/src/software_renderer.rt` (perspective-correct) |
| 12 | [apenugon/rattle-seeds](https://github.com/apenugon/rattle-seeds) @93962b7 | 0 | Apache-2.0 | ✅ | 12-20 | upstream | claims 0 axioms | n/a | `slab_pool/` (generational handles), `crc32/`, `spsc_queue/`, `ringbuf/` |
| 13 | [Zulut30/rattle-image](https://github.com/Zulut30/rattle-image) @59852df | 0 | MIT | ✅ | 12-20 | upstream | memory-safety verdict only | files | `codecs/src/{png,qoi,jpeg}.rt` over upstream zlib |
| 14 | [KakiGit/ratterm](https://github.com/KakiGit/ratterm) @b78a20c | 0 | MIT | ✅ | 12-19 | upstream | unproved (TCSETS ioctl trick) | terminal + **kitty graphics protocol** RGBA | `queue_kitty_image`, SGR mouse, kitty keyboard |
| 15 | [bruce3401/llm.rattle](https://github.com/bruce3401/llm.rattle) @d30cef9 | 2 | Apache-2.0 | ✅ | 12-19 | upstream | safe code; proved AVX-512 INT8 dot | n/a | `src/pool.rt` (persistent thread pool) |
| 16 | liubf21/rattle-lz4 · safdafang/rattle-lz4 | 0 | Apache-2.0 | ✅ | 12-20 | upstream | proved round trip | n/a | LZ4 for asset packs |
| 17 | jiayaoqijia/{slab,fixedbitset,smallvec,arrayvec}-rattle | 0 | **GPL-3.0-only** | ⚠️ combinable (see §6) | 12-19/20 | upstream | proved, 0 axioms | n/a | `slab/src/lib.rt`, `fixedbitset/src` |
| 18 | [draukabez/aino](https://github.com/draukabez/aino) @0892388 | 1 | MIT (fonts OFL) | ✅ | 12-20 | 3237c14 via Decryptu prebuilt | `--unproved` | Python HTTP server → browser | `src/png.rt` (decoder with inflate), `blend.rt` |
| 19 | [sadovsky/rattletoads](https://github.com/sadovsky/rattletoads) @4af0e0b | 2 | MIT | ✅ | 12-21 | 3237c14 (`RATTLE_COMMIT`) | `core/` proved against `spec/`; harness unproved | headless: raw palette frames, PPM | method (spec + proved core + unproved harness), not code |
| — | [Bndrwe/andrewframes](https://github.com/Bndrwe/andrewframes) | 195 | **none** | ❌ read only | 12-19 | unpinned | `--unproved` | raw RGBA on stdout → user pipes to ffmpeg | ideas: `ease.rt`, `font.rt` (TrueType), `paint.rt` |
| — | [mikolalysenko/ratnes](https://github.com/mikolalysenko/ratnes) | 3 | **none** | ❌ read only | 12-21 | 3237c14 (sha256 of source) | machine crates proved, 0 axioms | Python server → browser, Web Audio | ideas: `src/wav.rt` (integer mixer, resampler) |
| — | [codejunkie99/zerochrome](https://github.com/codejunkie99/zerochrome) | 131 | **custom, no-Anthropic/Claude** | ❌ do not read or use | 12-20 | — | — | ffmpeg | none |
| — | [ErikGoldman/Uroko](https://github.com/ErikGoldman/Uroko) | 0 | **source-available, games only** | ❌ | 12-21 | upstream | proved job schedule | n/a | design reading only (sparse-set ECS) |

## 2. Per-project notes

### 2.0 Baseline: the pinned stdlib and upstream examples (Apache-2.0, ours already)

Before taking anything third-party, check `../rattle/rattle/library` and `../rattle/rattle/examples`:

- **Floats** (`library/core/src/num/elementary/`, `library/core/README.md`): `sqrt`, `mul_add`,
  `recip`, `floor`/`round`, `powf`, `sin_cos`. exp, log, sin, cos, tan, atan2 and the inverse and
  hyperbolic functions are proved to within 2^-52 (f32) or 2^-56 (f64), with `_nearest` and
  `_faithful` variants. Shortest float-to-text is proved to round-trip. **We don't need a
  third-party float or trig library.** FangEngine and lanternwold hand-roll trig, which we should
  not copy.
- **SIMD**: portable `Simd` with masks and swizzles (`library/core/src/simd/`). Float lanes have
  elementary functions. AVX-512 `asm fn` is selected by the Bazel `processor` attribute.
- **Threads and sync**: `thread::spawn`, scoped threads (`library/std/src/thread/scoped.rt`),
  fork-join `thread::join`, `available_parallelism`. Atomics with invariants, a deadlock-free
  leveled `Mutex`, `RwLock`, `Barrier`, `Arc`, `OnceLock`.
- **Memory and collections**: `library/arena` (lock-free, `reset`; a good per-frame allocator),
  `library/bump`, `Vec`, `HashMap`, `BTreeMap`, `VecDeque`, `BinaryHeap`, and `core::slot::Slot<T>`.
  `library/third_party/rand_xoshiro` gives an RNG.
- **What std cannot do from pure Rattle**: no `mmap`, no general `ioctl`, and no fd passing
  (`io/messages.rt`: "no control data"). That rules out a pure-Rattle Wayland shm client, DRM/KMS
  and mmapped `/dev/fb0`. `UnixStream`, `TcpStream`, epoll and `memfd_create` exist, which is
  enough for an X11 core-protocol client.
- **`examples/zlib`**: proved inflate and deflate plus zlib framing. There is no CRC-32 and no gzip.
- **`examples/ray_tracer`** (~36k lines in 17 crates, `render` proved total):
  - `lanes/`: proved 8-wide `Floats`, `Vectors`, `Flags`, `Indices` (SoA SIMD).
  - `fast/threads.rt`: splits work into 256 pixel bands across threads.
  - BVH: `fast/plan.rt` (parallel build), `cuts.rt` (SAH), `prices.rt` (collapse to 8-wide),
    `tree.rt`/`node.rt` (AoSoA nodes).
  - `kernel/` + `avx2/`/`avx512/`: the hand-written traversal kernel.
  - `plain/vector.rt`: a 113-line proved f64 vector.
  - `claim/src/files.rt`: PPM output.

  Scenes are spheres and boxes only, and there are no triangles or window. Pieces import AnTT
  spec ghosts, so lifting one means bringing its specs or dropping its contracts.

### 2.1 Amir-BK/FangEngine (MIT): the best real-time starting point

- **Size**: about 31.6k lines of Rattle, written in Rust dialect in `.rs` files, plus mjs, shell
  and Bazel.
- **Proofs**: `tools/prove.sh` generates Bazel files and proves memory safety (the automatic
  Rust-dialect verdict, no functional contracts) for the engine and all software examples. `fang/`
  has 0 `unsafe`.
- **Window path**: `fangvk/` has about 170 `unsafe` and 92 externs (75 Vulkan, 17 xcb), and no
  axioms are declared. It is linked by `tools/build-vk.sh` with
  `cc … -l:libvulkan.so.1 -l:libxcb.so.1` and `link --unproved`. Layouts are checked by
  `tools/check-vk-layout.sh`.
- **Pixels**: the core rasterizes on the CPU and speaks a lockstep "FANG v2" stdin/stdout protocol
  to a Node bridge (`bridge/`), which forwards over WebSocket to a browser canvas. `worldvk
  --window` uses hand-written xcb (`fangvk/src/xcb.rs`, `window.rs`) plus Vulkan 1.0
  (`fangvk/src/gpu.rs`, 3.5k lines) with GLSL compiled to SPIR-V.
- **Input**: a 20-byte record (64-bit key mask plus relative mouse), or xcb key, button and motion
  events.
- **Determinism**: the frame loop never reads a clock. Worldgen uses threads.
- **Reuse**:
  - `fang/src/math.rs` (443 lines): Vec3, Quat with slerp, Mat4 perspective/look_at,
    column-major. Replace its own sin/cos/atan2 with std's.
  - `fang/src/render.rs` (969 lines): z-buffer, homogeneous clipping on all planes
    (`clip_plane`), backface culling, flat shading, fog. It has **no perspective-correct
    interpolation**.
  - `camera.rs`, `mesh.rs`, `anim.rs`/`skin.rs` (skeleton, FK, rigid skinning), `frame.rs`.
  - `fangvk/` as the reference GPU and window path.
- **Caveat**: README claims match the code.

### 2.2 Bndrwe/bob (MIT): offline renderer, mesh tooling, encoders

- **Size**: 15 `.rt` files (18.4k lines), plus about 14.5k lines of Python (MCP, bench, Blender
  tools) and 6.6k lines of C++/CUDA/Metal GPU ports. The "one 1.11 MB file" is the committed
  binary `dist/bob-linux-x86_64`, not the source; treat that binary as untrusted.
- **Proofs**: the release target `bob_with_symbols` is `proved = False`. `bob_proved` claims every
  operator, index, cast and float operation is proved safe. That is plausible, because
  `src/real.rt` wraps f64 in `MaybeNan` and `src/at.rt`/`conv.rt` check bounds at run time, but CI
  (`release.yml`) never builds it. Functional contracts exist only in `kernel/src/lib.rt`
  (watertightness, GLB container). No `unsafe`, FFI or axioms.
- **Output**: files only. No window, no input.
- **Reuse**:
  - `src/export.rt`, the most self-contained piece:
    - `deflate()` (fixed Huffman with hash chains, line 824);
    - `png()` (line 908);
    - `y4m()` (line 964; BT.601 4:2:0);
    - looping GIF89a (6×7×6 colour cube, Bayer dither, LZW);
    - `glb()` with PBR materials, `obj()`, `stl()`.
  - `src/math.rt`: V3, 3×4 Mat, exact quarter-turn `sin_cos`, PCG32 plus Owen-scrambled Sobol,
    radix sorts.
  - `src/mesh.rt`: Mesh, primitives, OBJ/STL loading.
  - `src/csg.rt`: BSP CSG with welding.
  - `src/render.rt`: triangle BVH, Principled-style BSDF, lights, denoiser, f64x4 `std::simd`
    traversal, and the `par_rows` scoped-thread scheduler (line 2799).
  - `kernel/`: proved GLB layout.
- **Coupling**: modules share the `Real`, `At` and `conv` helpers, so they lift as a group.

### 2.3 mikamika06/rattle-wasm (Apache-2.0): browser target

- **What it is**: a separate tool, not a compiler fork. It is a Rattle program that links six
  upstream compiler crates (mir, layout, encoding, …) and turns the `.rtm` files from `rattle mir`
  into wasm.
- **Pinning**: `scripts/pins.sh` pins 3237c14 plus toolchain and compiler sha256 values. It must be
  built from the same tree as the compiler, which our pin satisfies.
- **Trust**: unverified. It is tested differentially against upstream's interpreter (643 of 754
  upstream tests). MIR-level proofs carry over; the backend theorem does not.
- **Limits**: FFI traps and there are no sockets. Threads become workers on shared memory. SIMD is
  lowered to scalar code. About 1.5–1.6× slower than native after wasm-opt.
- **Display**: syscalls become JS imports (`host/*.mjs`). Frames go to stdout with an "HBF1" header
  and are blitted to a canvas (`host/frames.mjs`, `web/play/`). Keys arrive on stdin.
- **Others**: RattleNative/rattle-wasm (MIR→WAT, scalars only, needs a fork) and
  justbecauselabs/rattle-wasm (regex Rattle→Rust translation, no original Rattle) are not usable.

### 2.4 avias8/rpui (Apache-2.0): FFI-free X11

`crates/rpui_x11/src/lib.rt` (350 lines) speaks the X11 wire protocol over **TCP to
127.0.0.1:6000+N**, so it needs `xhost`/`-ac` and handles no Xauthority. It covers CreateWindow,
PutImage (ZPixmap), the keyboard map and events.

It uses no `unsafe` and no FFI, but today it is built `--unproved`. Nobody has tried to prove it
yet. Also in the repo: an SDF 2D rasterizer (`raster.rt`) and a PNG encoder.

### 2.5 johnpyp/rattle-libs (MIT OR Apache-2.0): pragmatic SDL2 host and codecs

A 742k-line monorepo (2,983 `.rt` files). The compiler is a 3237c14 prebuilt, sha256-pinned in
`tools/bootstrap.sh`. 480 of 493 targets are `proved = False`.

- **`lib/rune/host`** (4.3k lines; also pulls in dbus, media and rune core/gpu/paint):
  - `Window::open`, and `present(w, h, rgba)` through a streaming SDL texture (`sdl/stream.rt`) or
    GLES (`sdl/gles.rt`).
  - `events(timeout)` returns `rune_core::Event` (`core/src/input.rt`: PointerMove/Down/Up,
    Scroll, KeyDown/Up, Text, Resize, Close). No relative-mouse mode is bound.
  - Links `-l:libSDL2-2.0.so.0`, libX11 and libxcb dynamically through `cc_deps`.
  - `lib/rune/gpu` is GLES2 over EGL. `layer_shell` binds libwayland.
- **`lib/media`**: PNG including APNG (`png/src/animation/`), GIF/LZW, JPEG, WebP, BMP, TIFF,
  resize. It carries Bun, IJG and libwebp notices, which must be kept.
- **`lib/compression`**: deflate, zlib, gzip, zstd.

### 2.6 smol-hu/plumb (Apache-2.0): fixed-point maths

Q16.16 2D rigid bodies in one 3.7k-line `core/src/lib.rt`, all `#[total]`, with 102 `ensures` and
0 axioms, `unsafe` or unproved modules. It proves no overflow and conservation of linear momentum,
but not that the physics is correct.

Carve out the Q16.16 helpers, `isqrt_u64` and `sin_q16`/`cos_q16` (around line 355). These fit
the vision's fixed-point deterministic core.

ngomes82/evenstep (10.9k lines of Q16.16 2D physics with CCD and joints) is richer, but it has
**no licence**.

### 2.7 IndyWH/music-box-tracker (AGPL-3.0-or-later): audio mixing

The proved core renders 48 kHz samples (`core/player/src/paula.rt`, `sound.rt`, `tracks.rt`), with
full contracts and no FFI. SPDX headers and NOTICE are correct.

A Rust egui + cpal window runs the core as a child process over stdin/stdout and plays the sound.
That "proved core in a subprocess, native front end" split is a working pattern for us too.
`core/files/src/wav.rt` reads WAV; it doesn't write it.

### 2.8 gersh/hognose (Apache-2.0): proved raster and I/O loop

A verified browser engine (50k lines of `.rt`, about 240 `.antt` files), proved total or
never-panics with no FFI or `unsafe`.

- `raster/src/lib.rt`: a proved 2D rasterizer (writes stay inside the canvas).
- `image/`: proved PNG, GIF and JPEG decoders.
- `vnc/src/*.rt`: a pure-Rattle VNC/RFB server, proved for "whatever a client sends". This is a
  fully proved way to show frames and receive keyboard and mouse input.

### 2.9 Smaller but useful

- **iluebbe/coilson**: proved JSON (740 lines), keeps member order, exact f64. Nesting is capped
  at 128, which is fine for glTF.
- **mikamika06/lanternwold**: a terminal voxel game, `proved = True` with `whole_program`, no FFI.
  Raw mode is set by `stty` from a shell script, outside Rattle.
  - `halfblock/src/input.rs`: kitty key-release protocol decoder.
  - `Clock::pace` for timing.
  - `wold/src/render.rs`: threaded voxel DDA.
  - Its `web/` build uses rustc, not rattle-wasm.
- **0xHayd3n/threert**: its wasm is produced by `tools/rt2rs/rt2rs.py` (contracts stripped, then
  rustc), and the native build was last checked `--unproved`. Still, `crates/math/src/` (about 5k
  lines: mat4, quaternion, frustum, ray) and `crates/core/src/software_renderer.rt` (edge
  functions, **perspective-correct interpolation**, near clipping, Blinn-Phong) are the best
  references for those algorithms. They must be compile-checked with the real compiler before use.
  Copyright Eugene Hauptmann (derived from threers), MIT.
- **apenugon/rattle-seeds**: `slab_pool/src` (352 lines) is a generation-counted, ABA-safe handle
  pool. It is the closest thing to a slot-map, and it claims 0 axioms. `crc32/` fills the CRC gap
  left by upstream zlib.
- **Zulut30/rattle-image**: `codecs/src/png.rt` (227 lines of encode and decode over upstream
  `examples/zlib`), plus QOI and JPEG. Memory-safety verdict only.
- **KakiGit/ratterm**: SGR mouse, kitty keyboard, diff renderer, and kitty graphics protocol
  (`queue_kitty_image`). Gives a real RGBA pixel path in kitty, WezTerm and Ghostty, which is
  handy for a TUI inspector or a headless debug view. Raw mode uses a TCSETS ioctl trick that
  proved builds reject.
- **bruce3401/llm.rattle**: `src/pool.rt`, a ~130-line persistent thread pool (atomic round
  counter, spin then sleep).
- **xuckless/ratio**: `src/steal.rt`, 32 lines of proved work-stealing arithmetic.
- **liubf21 / safdafang rattle-lz4**: proved LZ4 round trip. liubf21 adds AVX2 decode.
- **jiayaoqijia/\***: proved, 0 axioms, but **GPL-3.0-only** (§6).
  - `slab` uses plain `usize` keys with no generation.
  - `fixedbitset` is suited to component masks.

### 2.10 Surveyed, not reusable (why)

- **ShuaixinHuang/sculta-rattle** (GPL-3.0, 170★): one 338-line `src/main.rt` in Rust dialect,
  compiled with rustc. The real work is Python (`manifold3d`).
- **Rito-w/rattleform**: no licence. Built `--unproved`. CLI, PNG and GLB are in Python. Its
  surface-nets and SDF ideas are worth reading.
- **olekspa/rattle-blender-win64** (Apache-2.0 + MIT): an older Bob snapshot, built with a Windows
  fork. Use upstream Bob instead.
- **xiaokaizhou/veltrix**: the engine is C (`native/veltrix.c`). The Rattle crates are never built.
  LICENSE is truncated.
- **gsing120/rattle-mesh**: no Rattle at all (`mesh.py`).
- **SamG-Coder/RattleSnake (+Demos)** (Apache-2.0): needs fork SamG-Coder/rattle@9ee7c0d, which
  lowers a Rattle subset to C through a 196-line AnTT backend. Proofs are not enforced, and the
  code is C-style. Its 120-line scanline rasterizer has no perspective correction.
- **haow85/OpenGL_in_Rattle**: no licence. Its README admits it was never built with Rattle.
- **Raikzer/rattle-vulkan**: no licence. 20 commands, with a Rust host doing setup.
- **WmjXiaoJun/rattlegpu**: only a wgpu validation layer and a WGSL front end, no device. Could
  matter later for WGSL validation.
- **reikys/rattle-video-lab** (Apache-2.0): I420→NV12 and box resize only. H.264 decoding is
  libav in C, and the code is unproved.
- **malazooads-blip/rattle-files**: no licence. Its `build.sh` is the clearest example of linking a
  **dynamic glibc FFI image**: `rattle imports` → `cc` against the GTK, GStreamer and GLib `.so`
  files → `rattle link --unproved --image … --foreign-stack 2097152`. `src/ffi.rt` binds variadic
  C functions with several fixed `#[link_name]` signatures. Copy the pattern, not the code.
- **codejunkie99/rattledoc**: no licence. The shipped binary is Rust produced by a Python
  transpiler.
- **Bndrwe/andrewframes**: the HyperFrames alternative. No licence. Built `--unproved`. Writes raw
  RGBA to stdout and prints an ffmpeg (libx264) command line. Good ideas: `ease.rt` (CSS
  cubic-bezier), `font.rt` (TrueType cmap/glyf), `paint.rt` (exact-coverage scanline).
- **codejunkie99/zerochrome**: the Remotion alternative. The licence excludes Anthropic and Claude.
  Its MP4 path is ffmpeg, and it has `--unproved`/`extern "C"` hits despite the "502/502 proofs"
  headline. **Do not read or use.**
- **mikolalysenko/ratnes** and **sadovsky/rattletoads**: neither has an audio device or a window.
  ratnes (no licence) routes through a Python server and Web Audio. rattletoads writes PPM. The
  rattletoads method (a spec, a proved core, an unproved I/O harness) is the model for
  mimesis's sim/platform split.
- **mk-murayama/rattle-float**: targets a different language (RattleSolana/rattlec).
- **mikeest1972/rattle-numpy**: "proofs not yet checked".
- **ZW471/ml-with-rattle**: CUDA FFI plus declared axioms.
- **babang1da/rattle-plot**: 0 `.rt` files.
- **ErikGoldman/Uroko**: a sparse-set ECS with a proved job schedule, deltas and snapshots
  (`rattle/storage/src/{sparse_set,entity,column}.rt`, `rattle/schedule`, `rattle/jobs`). Its
  licence forbids distribution as a library or SDK and forbids commercial forks, so it is
  incompatible. Read it for design ideas only.

**Not found anywhere**: audio device output in Rattle (no ALSA, PulseAudio, PipeWire, OSS or SDL
audio bindings), an H.264 encoder or MP4 muxer, a Wayland client in pure Rattle, a glTF importer,
or a generational slot-map crate beyond rattle-seeds' `slab_pool`.

## 3. Toolchain distribution

### 3.1 Reproducible bootstrap and the reference hash

`build/rattle` at 3237c14 hashes to
**`f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0`**.

- **Independent reports**: about ten bootstraps report this hash in
  [anthropics/rattle#13](https://github.com/anthropics/rattle/issues/13) (8 comments contain it).
  The machines differ: a GitHub 4-vCPU runner, EPYC 7B13/9B45, Ryzen 9800X3D under WSL2, Ryzen
  9950X, and a 128-core box, on Ubuntu 24.04, Ubuntu 26.04 and Debian 12.
- **Public CI logs**: two print "Stages 4 and 5 are equal" followed by the hash:
  [CS21B043/rattle-bench run 50370021049](https://github.com/CS21B043/rattle-bench/actions/runs/50370021049)
  and [mikolalysenko/ratdis run 50413072999](https://github.com/mikolalysenko/ratdis/actions/runs/50413072999).
- **Not official**: upstream does not claim cross-machine reproducibility, and no Anthropic
  account has commented on #13.

Why it reproduces:
- The AnTT+musl image is built with `trim-paths = "all"`, `--build-id=sha1`, `cargo --offline`,
  `env -i`, a checked `Cargo.lock`, rust-lld and self-contained musl.
- Rust is pinned to nightly-2026-08-15, and no `target-cpu` is set.
- Codegen follows `--processor` (default x86-64-v3) and never probes the host CPU.

What could break it for us:
- a `~/.cargo/config.toml` with `target-cpu=native` or a linker override, or `RUSTFLAGS`;
- rustup losing that nightly, or a crate being deleted from crates.io (yanked alone is fine;
  `serde_core 1.0.229` is yanked and breaks only `bootstrap/notices.sh`);
- running `./bootstrap.sh <given-compiler>`, which trusts the given compiler.

### 3.2 Prebuilt compilers

None has GitHub artifact attestations. All require x86-64 with AVX2 (no AVX-512), and all are
Apache-2.0 unless noted.

| Repo | ★ | Commit | Provenance | Ships | `rattle` sha256 |
|---|---|---|---|---|---|
| [mikamika06/rattleup](https://github.com/mikamika06/rattleup) | 3 | 3237c14 | built on an EPYC VM; the release bot only re-downloads | 1.2 GB: compiler, stdlib, **recorded proof results** | f33002fb |
| [Decryptu/rattle-prebuilt](https://github.com/Decryptu/rattle-prebuilt) | 3 | 3237c14 | off-CI, Ubuntu 26.04 | 286 MB: source tree + compiler (may include caches) | f33002fb |
| [oh-meh/rattle-unofficial-build](https://github.com/oh-meh/rattle-unofficial-build) | 3 | 3237c14 | recipe scripts, off-CI | compiler + stdlib `.rti` | f33002fb |
| [Abreto/rattle-prebuilt](https://github.com/Abreto/rattle-prebuilt) | 1 | 3237c14 | two Debian 12 bootstraps, 4091/4092 tests | compiler only, 33 MiB | f33002fb |
| [CS21B043/setup-rattle](https://github.com/CS21B043/setup-rattle) | 0 | 3237c14 | **public GitHub Actions build**, hand-uploaded asset | compiler only; checks archive **and** binary hash | f33002fb |
| [rattle-tools/rattle-toolchain](https://github.com/rattle-tools/rattle-toolchain) (+ setup-rattle) | 4 | 3237c14 | hand-uploaded from WSL2 | 105 MB; `full` image bakes in proofs | f33002fb |
| [martinshane/rattle-toolchain](https://github.com/martinshane/rattle-toolchain) | 0 | 3237c14 | kaniko on RunPod | 1.2 GB image with **proof pack** | f33002fb |
| [dvelkow/rattle-prebuilt](https://github.com/dvelkow/rattle-prebuilt) | 0 | 3237c14 | **modified flags** (x86-64-v3, opt-s, ICF) | compiler + stdlib | `68ba8c…`: **can't be checked** |
| [ngmisl/rattle-toolchain](https://github.com/ngmisl/rattle-toolchain) | 1 | 3237c14 | off-CI | bare binary | f33002fb, but **MITNC licence (excludes Anthropic/Claude)** |
| [zeroae/antt](https://github.com/zeroae/antt) | 0 | 3237c14 | GitHub Actions + **SLSA v1** via npm | AnTT only | n/a |

**Trust model.** A binary whose sha256 equals f33002fb is byte-identical to what independent
bootstraps of 3237c14 produce. That is as good as building it ourselves, given that we already
trust upstream's sources, the Rust nightly and the crates in `Cargo.lock`.

Archive hashes and recorded proof results prove nothing. `THREAT_MODEL_DETAILS.md` says
`--define checked=take` can "make any claim pass", and stale AnTT caches have accepted false
statements. **Never take prechecked proof results or Bazel/AnTT caches from anyone**: this rules
out rattleup's, martinshane's and rattle-tools `full`'s bundled proofs, and maraca's.

**Recommendation.**
1. Keep BUILDING-RATTLE.md option B: bootstrap 3237c14 ourselves with a clean `CARGO_HOME` and no
   global cargo config. Refuse to publish unless the result equals f33002fb, and state the
   cross-check in the release notes. Ideally run it once in GitHub Actions with
   `gh attestation`, as CS21B043 showed is possible on a free runner plus swap.
2. Until then, `scripts/fetch-toolchain.sh` may download a compiler-only prebuilt (Abreto, oh-meh
   or CS21B043), but it **must hash the extracted `rattle` binary** against f33002fb, not just the
   archive.
3. For CI, copy CS21B043/setup-rattle's pattern into our own workflow, pointed at our release:
   download, check the binary sha256, install into `rattle/build/rattle`, and keep a repo-scoped
   Bazel disk cache. Don't depend on a 0-star third-party action.

### 3.3 Ports, forks, package managers

- **macOS/ARM** (for contributors only; the gate stays x86-64 Linux):
  - [punnerud/rattle-macos](https://github.com/punnerud/rattle-macos) (Apache-2.0, 17★) is the
    most mature: 147 commits past 3237c14, native arm64 Mach-O, a self-hosting fixpoint, its own
    linker, a native prover, and releases with SHA256SUMS. saadfikri/rattle-mac repackages it.
  - [jiayaoqijia/rattle-arm](https://github.com/jiayaoqijia/rattle-arm) (GPL-3.0, 17★) **links a
    GPL runtime into every arm64 binary**. That is AGPL-compatible but binding, and it is not a
    route for release builds.
  - **Proofs on ports**: contracts are checked up to MIR, but the arm64 lowering is only tested.
    `asm fn`/AVX-512 and FFI may not work. Windows ports are unusable (unpublished seed compiler,
    no licence).
- **Forks**:
  - [openrattleorg/rattle](https://github.com/openrattleorg/rattle) (45★) is 1729 commits ahead in
    four days, including 184 commits touching `antt`, the trusted kernel. Merges land minutes apart.
  - rattlelang/rattle (22 ahead), ever-guild/rattle (23) and Tom-R-Main/OpenRattle (15) diverge
    less.
  - No graphics project we checked depends on a fork, except SamG-Coder's and olekspa's Windows
    work. **Stay on upstream 3237c14.**
- **Package managers**: snekpm, crotalus, rattlebell (5 example packages), maraca (370 "seeds",
  installs prechecked proofs), Zdgsd/rattle-pm, rattle-tools/rattle-package and hiss. All are 1–3
  days old, and none has graphics packages beyond maraca's `andrewframes`/`libpng`. **Stay with
  Bazel plus vendored, SHA-pinned sources under `third_party/`.**

## 4. Reuse plan by subsystem

"Port" means copy into `third_party/<name>/` (or adapt into `engine/`) with its licence and NOTICE
entry, then make it build **proved** under our toolchain. "Reference" means read, then write our
own.

| Subsystem | Best upstream source | How | Proof plan | Gaps we must fill |
|---|---|---|---|---|
| **Maths: float** (render side) | pinned stdlib (`core::num::elementary`, `Simd`) + ray tracer `lanes/` | use directly | already proved | vec/mat/quat types: write our own, following FangEngine `fang/src/math.rs` conventions (column-major Mat4, perspective, look_at, slerp), with threert `crates/math` (frustum, ray) as a second reference |
| **Maths: fixed point** (deterministic sim) | smol-hu/plumb `core/src/lib.rt` (Apache-2.0) | port the Q16.16 core, `isqrt_u64`, `sin_q16`/`cos_q16` | already proved: keep the `#[total]` contracts | 3D fixed-point vectors and quaternions; a Q-format decision (Q16.16 vs Q32.32) |
| **ECS / storage** | stdlib `arena`, `bump`, `core::slot`, `HashMap`; apenugon/rattle-seeds `slab_pool` (Apache-2.0) | port `slab_pool` as the generational-handle seed | claims 0 axioms; re-verify | sparse-set component storage and a scheduler. Uroko is the design to study, **not copy**. jiayaoqijia `slab`/`fixedbitset` only if we accept GPL-3.0-only files (§6) |
| **Jobs / threads** | stdlib `thread::scope`, `thread::join`, ray tracer `fast/threads.rt` | use directly | proved | a persistent pool: reference llm.rattle `src/pool.rt` (Apache-2.0) and ratio `src/steal.rt` |
| **3D raster renderer** | FangEngine `fang/src/{render,camera,mesh}.rs` (MIT) | port (clipping, z-buffer, culling) | memory safety proved today; add contracts (framebuffer writes in bounds) | perspective-correct interpolation and texturing (reference threert `software_renderer.rt`), SIMD tiles (ray tracer `lanes/`), multithreaded bins (`fast/threads.rt`) |
| **Path tracer** (offline / showcase) | upstream `examples/ray_tracer` (BVH, lanes, threads) + Bob `src/render.rt` (MIT: triangle BVH, BSDF, `par_rows`) | port upstream BVH and lanes; port Bob's triangle and BSDF parts | upstream proved; Bob safety-only (unverified in CI) | triangle support in the upstream-style 8-wide BVH |
| **Skinning / animation** | FangEngine `anim.rs`, `skin.rs` (MIT) | port | memory safety | GPU-free dual-quaternion skinning if needed |
| **Window / input (Linux)** | **Proved path:** avias8/rpui `rpui_x11` (Apache-2.0). **Pragmatic path:** johnpyp/rattle-libs `lib/rune/host/src/sdl/` (MIT/Apache) or FangEngine `fangvk/src/xcb.rs` (MIT) | proved: port rpui_x11, switch TCP to `UnixStream` on `/tmp/.X11-unix/X<n>`, add MIT-MAGIC-COOKIE-1, ButtonPress/MotionNotify, Grab/WarpPointer, PutImage. Pragmatic: an SDL2 FFI crate | proved path needs no FFI (not yet tried by anyone). The SDL/xcb crate is `proved = False` in its own crate, with a dynamic glibc image (rattle-files `build.sh` pattern) | MIT-SHM is impossible without mmap (PutImage at 720p60 is ~220 MB/s, fine locally). Wayland needs fd passing (SDL path only). Fallbacks: hognose VNC (proved), evdev `read` + `/dev/fb0` `write` |
| **GPU** (later, optional) | FangEngine `fangvk/src/gpu.rs` (MIT, Vulkan 1.0 + xcb) | reference / port into an unproved crate | unproved FFI | everything beyond a CPU renderer; no Rattle wgpu device exists |
| **Audio** | mixer: IndyWH/music-box-tracker `core/player/` (AGPL-3.0, proved) | port the mixer | proved | **device output does not exist in Rattle**: write an ALSA `snd_pcm_*` or SDL2-audio FFI crate (unproved), or pipe PCM to an external player. Write our own WAV writer; ratnes `src/wav.rt` is a good design but has no licence |
| **Browser demo** | mikamika06/rattle-wasm (Apache-2.0) + its `host/*.mjs`, `web/play/` | run `rattle mir` with our compiler, then rattle-wasm, then the JS host (RGBA frames out, keys in) | native MIR proofs carry; the wasm backend is unverified | engine must be FFI-free on this path (FFI traps); no WebGL/WebGPU imports yet. Fallback: FangEngine's Node + WebSocket bridge around the native binary |
| **Asset formats** | JSON: iluebbe/coilson (Apache, proved). glTF/GLB writer: Bob `export.rt` + proved `kernel/` (MIT). OBJ/STL: Bob `mesh.rt`/`export.rt`. PNG: Bob `png()` or Zulut30 `codecs/src/png.rt` (MIT) over upstream `examples/zlib`; full codecs: rattle-libs `lib/media`. CRC-32: rattle-seeds `crc32`. LZ4 packs: liubf21/safdafang | port | coilson, zlib and lz4 proved; the others are safety-only | **a glTF importer** (none exists): build it on coilson + upstream zlib. Texture cache: QOI would be ideal, but ThomasParas/qoi has no licence (ask, or reimplement from the spec) |
| **Video capture** (showcase) | Bob `export.rt` `y4m()` + `gif()` (MIT); APNG: rattle-libs `lib/media/png/src/animation/` | port; write `.y4m` (or raw RGBA on stdout) from a deterministic replay, then convert with an external `ffmpeg -i f.y4m f.mp4` | the encoder is pure Rattle and safety-provable; ffmpeg stays outside the engine | no H.264/MP4 in Rattle, and not worth writing. Don't use zerochrome or andrewframes code (licences) |
| **Text / UI** (debug overlay) | rattle-libs `lib/svg`, rpui `raster.rt` (Apache) | reference | — | a TrueType parser: andrewframes `font.rt` is the best design but has no licence. hognose `raster` is a proved 2D option |
| **Terminal / TUI inspector** | KakiGit/ratterm (MIT): kitty graphics + SGR mouse; lanternwold `halfblock/` (Apache) | port | ratterm's raw mode is unproved (TCSETS) | none |
| **Toolchain distribution** | our own bootstrap, cross-checked against f33002fb; CS21B043/setup-rattle as the CI pattern | §3 | — | publish `toolchain-3237c1496bb7` with sha256 and an attestation |

## 5. What the ecosystem teaches about architecture

1. **Split proved core and unproved shell.** The projects that are honestly proved all keep the
   core pure and push I/O into a separate unproved harness or process: FangEngine's lockstep
   protocol, music-box-tracker's core subprocess, rattletoads' harness, hognose's proved VNC loop.
   This matches the vision (only window, input and audio at the FFI edge). Put each FFI binding in
   its own `proved = False` crate that the simulation crates never depend on.
2. **Deterministic stepping without clocks** (FangEngine, lanternwold, ratnes) makes replay-based
   tests and video capture trivial.
3. **Memory-safety verdicts are cheap.** Rust-dialect code gets them automatically (FangEngine,
   lanternwold), so porting MIT Rust-dialect code into a proved crate is realistic. Functional
   contracts are where the real work is.
4. **Be sceptical of "proved" headlines.** Check `BUILD.bazel` for `proved = False`/`unproved`,
   build scripts for `--unproved`, and whether CI ever builds the proved target (Bob doesn't).

## 6. Licence notes

mimesis is AGPL-3.0. For anything we copy, add an entry to `NOTICE` (as is already done for the
Rattle skills), keep the upstream LICENSE text next to the code (for example
`third_party/<name>/LICENSE`), keep SPDX headers, and record the source URL and commit.

- **MIT** (FangEngine, Bob, rattletoads, aino, threert, ratterm, Zulut30, plus the MIT half of
  rattle-libs): compatible. Keep the copyright notice and permission text.
- **Apache-2.0** (upstream Rattle, rpui, rattle-wasm, plumb, coilson, hognose, lanternwold,
  rattle-seeds, lz4, llm.rattle, rattle-libs): compatible one way, into GPLv3/AGPLv3. §4 requires
  keeping LICENSE and any NOTICE file, and marking modified files ("Modified by the mimesis
  contributors"). rattle-libs `lib/media` bundles Bun, IJG and libwebp notices, which must come
  along.
- **AGPL-3.0-or-later** (music-box-tracker): directly compatible.
- **GPL-3.0-only** (jiayaoqijia/\*, sculta-rattle): AGPLv3 §13 and GPLv3 §13 explicitly allow
  combining GPLv3 and AGPLv3 code in one work. The GPL files stay under GPL-3.0-only, and the
  combination is conveyed under both. This is usable, but it leaves GPL islands, and "-only"
  blocks a future move to a later AGPL version. Prefer Apache/MIT alternatives (rattle-seeds
  `slab_pool` over `slab`).
- **jiayaoqijia/rattle-arm**: its GPL runtime is linked into every arm64 binary it builds.
  Compatible, but don't use it for releases.
- **No licence = all rights reserved. Read only, never copy**: andrewframes, ratnes, rattleform,
  rattledoc, rattle-files, OpenGL_in_Rattle, rattle-vulkan, ThomasParas/qoi, image-rt/rattle-png,
  jimmychung28/rattle-png, evenstep, rattle-ode, rattle-kernels, rattle-rng, pocket-snake. Where
  one would really help (qoi, image-rt/rattle-png, ratnes `wav.rt`, andrewframes `font.rt`/
  `ease.rt`), open an issue asking the author to add MIT or Apache-2.0. Until then, reimplement
  from the public spec without looking at their code while writing.
- **Incompatible custom licences: do not use**:
  - codejunkie99/zerochrome: its MIT variant excludes Anthropic and any use "for the benefit of
    Claude models". mimesis is developed with Claude, so we must not use it even as reference.
  - ngmisl/rattle-toolchain: MITNC, with the same exclusion plus a non-commercial clause.
  - ErikGoldman/Uroko: source-available, games only, no library or SDK distribution.
- **Mislabelled on GitHub**: xiaokaizhou/veltrix (LICENSE truncated; files say Apache-2.0) and
  gsing120/rattle-mesh (actually MIT, but contains no Rattle). johnpyp/rattle-libs shows as
  Apache-2.0 but is dual MIT/Apache-2.0.
- **Upstream**: Rattle's examples and stdlib are Apache-2.0 (SPDX headers, for example
  `examples/ray_tracer/plain/src/vector.rt`). Copying from `examples/` needs the same NOTICE
  treatment as the skills.
