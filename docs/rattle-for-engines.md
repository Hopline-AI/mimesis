# Rattle for engine developers

A primer for writing a game engine in Rattle. Every claim cites a file in the Rattle repo, with paths from the root of the checkout (the folder that holds `rattle/`, `antt/` and `skills/`), at the commit in [`RATTLE_REV`](../RATTLE_REV). The primer was written from those files alone, before we had a toolchain. The gate now builds and proves this repo's own code (see [BUILDING-RATTLE.md](BUILDING-RATTLE.md)), but most of what is described here hasn't been tried. Where something is inferred and not documented, the text says so.

**Summary.** Rattle is a Rust dialect in which every unchecked operation (overflow, indexing, float NaN, raw pointers) is a proof goal instead of a runtime check. It has the Rust feature set an engine needs: traits, generics, closures, `f32`/`f64`, `Simd<T, N>`, threads, atomics, `Vec`/`Box`. There is no `mmap`, no general `ioctl`, no way to start a process, and verified FFI is only an axiom. The realistic targets today are a **headless simulation core with proved invariants**, plus output through **stdout (PPM frames, ANSI terminal)**, **files**, **`/dev/fb0` by `write`** or **TCP sockets**. A real window means a C shim over FFI, and its contracts are taken on trust.

---

## 1. The language: what exists

Sources: `rattle/docs/GUIDE.md`, `rattle/docs/REFERENCE.md`, `skills/rattle/SKILL.md`.

| Feature | Status | Engine-relevant notes | Where |
|---|---|---|---|
| Structs, enums, `match`, modules | Yes | As in Rust | GUIDE "A guide to Rattle" |
| Traits, generics, associated types, `impl Trait`, `dyn` | Yes | **Generic code is compiled once by default.** Sizes and methods are passed at run time, like Swift, and monomorphization is only an optimization. An executable reserves 256 MiB (`table_space`) for those tables, and they are never freed. Types that are too large or nest too deeply (default depth 128) **abort at run time, even in a proved program**. | REFERENCE "Generic code is compiled once", "What is missing" |
| Named impls (`impl Ord for P as ByX`) | Yes | Several orderings or hashes for one component type | `rattle/tests/programs/orders/README.md` |
| Trait laws | Required | A handwritten `PartialEq`/`Ord` must prove its laws in `specs/Impls.antt` and `proofs/Impls.antt` | REFERENCE "Other rules" |
| Closures | Yes, with contracts | Calling an `F: Fn(u8)` leaves a goal for the closure's `requires` unless `F: Unconditional`. A closure for `map` or `filter` that needs a fact about the items gets no generated proof: "Use a `for` loop or `fold`". | GUIDE "Other features"; `rattle/compiler/proving/proof-terms/README.md` "What is unsupported" |
| Iterators | Yes | Many adapters lack functional contracts: "you can't prove anything that depends on what some iterators yield". An iterator can override only `size_hint`, `nth`, `nth_back`, `count`, `last`. | GUIDE "What is missing"; REFERENCE "Other rules"; `rattle/library/core/src/iter/` |
| Slices `&[T]`, `&mut [T]`, `split_at_mut` | Yes | `str`, `[T]` and `dyn Trait` aren't types: `&[T]` and `Box<dyn T>` are two-word library structs | GUIDE "Every type has a size" |
| `Vec`, `Box`, `Rc`, `Arc`, `HashMap`, `BTreeMap`, `VecDeque`, `BinaryHeap` | Yes | `Vec` and `Box` take an allocator; `String`, the maps, `VecDeque`, `Rc` and `Arc` don't. No `GlobalAlloc`, but `#[global_allocator]` exists. **Allocation failure aborts** unless you use the `try_` methods. | REFERENCE "What is missing"; `rattle/library/std/README.md` "Big ideas" |
| Arena and bump allocators | Yes, in the library | Useful for per-frame scratch memory | `rattle/library/arena/`, `rattle/library/bump/` |
| `Slot<T>`, `Slots` | Yes | Safe, flag-free "maybe initialized" storage that clauses see as `Option T`. The right tool for a sparse-set or pool without raw pointers. | REFERENCE "Empty slots and snapshots"; `rattle/tests/programs/by_hand/slots` |
| Linear types | **Default** | A type that isn't `Drop` or `Copy` must be consumed exactly once. Write `#[derive(Drop)]` for Rust behaviour, `T: Drop` on generics, `Box<dyn S + Drop>`. | GUIDE "Types are linear unless they implement `Drop`" |
| `f32`, `f64` | Yes | Every plain float operator has a goal that the result **isn't NaN**. The default tactic proves "not even `a * 2.0`". `MaybeNan<f32>`/`MaybeNan<f64>` have operators with no goals. Only the operators and `sqrt` rule out NaN, so `mul_add`, `hypot` or an iterator's `sum` can still yield one. | GUIDE "Operators need proofs"; REFERENCE "Operators need a proof"; `rattle/library/core/src/num/maybe_nan.rt` |
| Float math (`sin`, `cos`, `tan`, `atan2`, `exp`, `ln`, `powf`, `sqrt`, `floor` ...) | Yes, written in Rattle (no libm) | `f64::sin` has the contract `Near64 (sin self) result`, an error bound. `f32` versions are in `narrow`, including `sin_cos`. | `rattle/library/core/src/num/elementary.rt`, `elementary/trig.rt`, `elementary/narrow.rt` |
| SIMD `Simd<T, N>` (`f32x8`, masks, swizzles) | Yes | Operators need **no proof**: integers wrap, float lanes may be NaN. Contracts see the vector as a list of lanes. Casts, integer division and swizzles with non-literal indices go one lane at a time. | GUIDE "SIMD"; REFERENCE "Vectors"; `rattle/library/core/src/simd/`; `rattle/library/core/specs/Numbers/Simd.antt` |
| Verified inline assembly (`asm fn`) | Yes | Machine code proved against its contract. Never inlined. The rule's `processor` picks which CPU's code runs. There's no `asm!`/`core::arch`. | GUIDE "Other features"; `rattle/logic/assembly/README.md` |
| Threads | Yes | `std::thread::{spawn, join, scope}`. `join` over disjoint `&mut` slices "costs few proof lines". `Mutex<T, Leveled>` proves freedom from deadlock, but only for a `#[total]` `main`, which can't do IO. | GUIDE "Threads"; `rattle/library/std/src/thread.rt`; `skills/rattle/references/large.md` item 8 |
| Atomics | Yes | `Relaxed` behaves like acquire/release. `AtomicUsize::new(0)` in a static needs `const_eval = True`. | GUIDE "Threads"; `rattle/library/core/src/sync/atomic/` |
| `async`, pinning | Yes | `&pin mut` is part of the language. Async closures are limited. | GUIDE "Pinning and async" |
| `macro_rules!` | Yes | They can even write contracts (provisional) | `rattle/docs/MACROS.md` |
| Panics | Abort with `SIGILL` | No unwinding. Stack overflow is a silent `SIGTRAP`. | GUIDE "Panics abort" |

### Missing

From GUIDE and REFERENCE "What is missing": no `static mut`, `union`, `repr(packed)`, `repr(C)` on enums, `asm!`, `core::arch`, `include_bytes!` (so **assets can't be embedded**: load them from files), procedural macros, build scripts, package manager, `GlobalAlloc`, `read_volatile`, `#[link]`, `extern "system"`. Executables have function names but **no line tables or unwind info**, and an inlined function shows up under its caller in profiles. Only x86-64 Linux is supported (`rattle/README.md` "Limitations").

---

## 2. The OS surface (`std::os::linux`)

`rattle/library/std/src/os/linux.rt` has 292 public wrappers, one per syscall variant, each with a `Made`/`io` contract that says which call was made. Buffers are `&mut [u8]` with fixed lengths, for example `clock_gettime(clock, buf)` with a 16-byte timespec. The header comment explains the conventions (negative return = `-errno`, `None` = NULL, `may_pass` restrictions such as `open` needing `O_NOCTTY`).

| Need | Available | Missing |
|---|---|---|
| Timing | `clock_gettime`, `clock_getres`, `nanosleep`, `clock_nanosleep`, `timerfd_create/settime/gettime`. High level: `std::time::Instant::{now, try_now, elapsed}`, `std::thread::{sleep, try_sleep}` (`rattle/library/std/src/time/instant.rt`, `thread/sleeping.rt`) | `alarm`, `setitimer`, POSIX timers: signal-based timers are excluded by design (`rattle/logic/linux/calls/src/Calls.antt`, `left_out`) |
| File and pipe IO | `read`, `write`, `open`, `openat`, `pread64`, `pwrite64`, `lseek`, `sendfile`, `splice`, `pipe2`, `memfd_create`, `fsync`, `stat`/`statx`; `std::fs`, `std::io` | — |
| Readiness and multiplexing | `poll`, `ppoll`, `select`, `pselect6`, `epoll_*`, `eventfd`, `inotify_*`, `signalfd4` | `io_uring` |
| `ioctl` | **Only** `ioctl_tcgets`, `ioctl_tiocgwinsz`, `ioctl_fionread`, `ioctl_tiocoutq`, `ioctl_fionbio`, `ioctl_ficlone` (`linux.rt` ~4169–4280; whitelist in `rattle/logic/linux/signatures/src/Commands.antt`) | **`TCSETS` (no terminal raw mode)**, every `EVIOC*` (evdev grab/caps), every `FBIO*` (framebuffer info), all DRM/KMS, ALSA, `uinput` |
| Memory | Allocator only | **`mmap`, `munmap`, `mprotect`, `brk`, `madvise`, `shm*`**: "only MIR's own operations may" change the process's pages (`Calls.antt`, `left_out`; REFERENCE "What is missing") |
| Processes | `getpid`, `prctl_*`, `prlimit64` | `fork`, `execve`, `wait4`: "can't start a process" (std README) |
| Signals | `std::signal::Signals` (7 signals, read from a descriptor) | `sigaction`, `kill`; `Signals::new` fails once a thread has started (std README "IO, files and the process") |
| Networking | `socket`, `bind`, `listen`, `accept4`, `connect`, `sendto`, `recvfrom`, `setsockopt_*`; `std::net` | — |
| Randomness | `getrandom` | — |

Clocks, `sleep`, sockets and `process::exit` need an **unconfined** function (std README). So the game loop itself is unconfined and can't be `#[total]` or carry an `ensures`. Put contracts on the pure `update`/`render` functions it calls.

### What that means for an engine

**Game loop and timing.** Workable. `Instant::now()` (over `clock_gettime`; the wrappers make the syscall directly, so assume no vDSO fast path, which is inferred and not measured) plus `thread::sleep` or `clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, ...)` gives a fixed-timestep loop. `timerfd` + `poll` gives a frame tick that also waits for input on one `poll`. `now` and `sleep` panic if Linux refuses, so code that must not panic uses `try_now`/`try_sleep`.

**Input.**
- *Terminal:* `TCSETS` isn't wrapped, so a Rattle program **can't put the tty into raw/non-canonical mode itself**, and it can't start `stty` either. Workaround: a launcher shell script runs `stty raw -echo` (or `-icanon -echo min 0`), runs the binary, then `stty sane`. Inside, `poll` on fd 0 with a timeout, or `ioctl_fionbio` + `read`, gives non-blocking keys. `ioctl_tiocgwinsz` gives the terminal size.
- */dev/input/event\**: `open` (with `O_NOCTTY`) + `read` of 24-byte `input_event` records works with no ioctl. You need read permission (the `input` group), you can't `EVIOCGRAB` (keys still reach the console), and you can't query device capabilities. Reading `/proc/bus/input/devices` finds the keyboard.
- *Network:* a socket that receives key events from a browser or a tiny client is fully supported.

**Output.**
- *PPM to stdout or files:* proven route. The ray tracer demo writes `P6 w h 255\n` + bytes with `std::io::stdout().write_all` (`rattle/examples/ray_tracer/demo/src/main.rt`). Piping into `ffplay -f image2pipe -i -` or `mpv -` (inferred, not tested) turns a stream of frames into a live view.
- *Terminal:* ANSI escape codes and half-block characters over `write` to stdout. No raw mode, so see the launcher workaround above. `stdout` is line buffered only under a plain unconfined `main`, so build each frame in a `Vec<u8>` and send it with one `io::write_all` (std README "IO, files and the process").
- *Linux framebuffer `/dev/fb0`:* no `mmap` and no `FBIOGET_VSCREENINFO`, but `open` + `pwrite64`/`lseek`+`write` of a whole frame works in principle. Geometry comes from `/sys/class/graphics/fb0/{virtual_size,bits_per_pixel,stride}`. This works only on a VT with no compositor. 1080p at 32 bpp is about 8 MB per frame copied by syscall. Inferred, untested.
- *Window (X11/Wayland/SDL):* needs FFI (section 3). DRM/KMS and Wayland shared memory need `ioctl`/`mmap`, so they're unavailable natively.
- *Audio:* ALSA needs ioctls. Options are raw PCM to stdout piped to `aplay`, or FFI.

---

## 3. FFI and its verification cost

Source: `rattle/compiler/backend/abi/ffi/README.md`, example `rattle/tests/programs/assuming/`.

- **Declaring:** `unsafe extern "C" { safe fn f(x: u16) -> u16 ensures { .. }; }`. Allowed types: numbers, `bool`, `char`, raw pointers, references, `NonNull`, `extern "C" fn`, `#[repr(C)]` structs with no `align`, and integer-`repr` enums. **A slice parameter becomes two C parameters (pointer, length)**, which suits `present(const uint32_t *px, size_t n)`. No unions (so no `SDL_Event` directly), and no variadics without one declaration per signature.
- **Building:** a crate with an `extern` block lists `cc_deps` (or `rust_deps`), and so does every binary above it. The image is always linked with Rust's toolchain and std, which adds trusted code. libc starts the process, and each Rattle thread is a pthread.
- **Verification:** an import's contract is **an axiom**. A proved binary lists them, e.g. `axioms = ["app::ffi::*"]`, and "no theorem covers the resulting executable" (GUIDE "What is missing"). A verdict with axioms **refuses** `extern "C" fn` callbacks or pointers to them, imports whose contract is about IO or locks, and headers with function pointers, `dyn`, ghost parameters, tuples and more. **A program that foreign code calls into needs `proved = False`.** So callback-driven APIs (GLFW callbacks, audio callbacks) force an unproved binary.
- **Stack:** foreign code gets `foreign_stack` bytes, 100 KiB by default. GPU drivers and SDL may need more.
- **Practical design:** write a tiny C shim (`shim_open(w, h)`, `shim_poll_key() -> i32`, `shim_present(px: &[u32])`, `shim_close()`) over SDL2 or Xlib with only scalar and slice signatures and no callbacks. Declare it `safe` with minimal or no `ensures`. The engine core stays proved, the windowed binary gets a verdict "modulo shim axioms", and a pure-Rattle stdout/PPM binary is kept as the fully verified target.

---

## 4. Proved vs `--unproved`, and the fast loop

Sources: `rattle/README.md` "Building without proofs", GUIDE "Setting up a crate", REFERENCE "A crate", `skills/rattle/SKILL.md` "The loop".

- `bazel build //pkg:name` **proves everything** (the crate, its `#[test]`s, and its dependencies' proofs). It fails unless every proof checks. The first build in a module checks Rattle's logic and library, about 5 minutes on 12 cores, and "each module checks the logic and the library's proofs again".
- `bazel run //pkg:name.dev [-- --only PREFIX]` rechecks only what changed, in seconds for a small crate, but gives **no verdict**. This is the inner proof loop. `NAME.tests.dev` covers tests.
- `proved = False` in a rule, or `rattle build --unproved [--incremental | --watch]` without Bazel, **skips proofs**. "Rattle makes no guarantees for these builds, and even safe code can corrupt memory." In plain Rattle **an unproved build checks no index or overflow** (`skills/rattle/references/large.md` item 2). The Rust dialect (`#![dialect(Rust)]` or `.rs`) does insert aborting checks (`rattle/tests/dialect/README.md`, `checked_operations`), so prototype gameplay code there.
- `o3 = True` (+ `whole_program = True`) for release, and `fuel = 0` to keep function names in profiles.
- Recommended workflow (`skills/rattle/references/large.md`): a second `rattle_binary` with `proved = False, o3 = True, whole_program = True` to run, test and time. **Prove once the design holds still**, since edits rename goals.

---

## 5. What contracts and proofs look like for numeric code

**Integer and grid code** is cheap. Overflow and bounds goals plus a default tactic (`pub from Rattle.core.specs.Lemmas.Auto use auto as default_tactic` in `proofs/Lib.antt`) usually suffice. Loops need an invariant in `proofs/Invariants.antt` (REFERENCE "A loop"). See `engine/core/src/lib.rt` in this repo.

**Plain floats** are expensive. `rattle/tests/programs/quadratic/roots/src/lib.rt` needs `requires { specs.IsModerate a × ... }` just to rule out NaN in `b * b - 4.0 * a * c`, and its `proofs/NoNan.antt` is pages of IEEE lemmas (`RattleSep.Proofs.Ieee.*`). For a physics step that is prohibitive. Options:
1. `MaybeNan<f32>` everywhere, with no goals and no NaN guarantee.
2. `Simd` lanes, which have no NaN goals either.
3. The ray tracer's approach for the parts worth it.

**The ray tracer** (`rattle/examples/ray_tracer/README.md`) is the reference:
- The spec is a non-deterministic path tracer over **exact reals** in AnTT (`optics/specs/*.antt`, about 170 lines). Implementations are allowed an ε tolerance, so a float implementation can refine it: `render(scene) ensures { result ∈ picture (3 ÷ 100_000) net scene.now }` (`fast/src/lib.rt`).
- Rounding error is bounded **per operation** (`lemmas/specs/Near.antt`) and composed.
- **SIMD:** the `lanes` crate (`lanes/src/floats.rt`) wraps `core::simd::f32x8` in a `Floats` struct whose `Model` is `Lanes Float`. Each method's contract says what happens in one lane, e.g. `load(list, start) requires { start + 8 ≤ length list.now } ensures { Loads list.now start result }`. Hot BVH traversal uses a verified AVX2/AVX-512 `asm fn` (`avx2/machine/src/lib.rt`), selected with `--define=kernel=avx512`.
- **Threads:** pixels are independent, so bands are rendered by spawned threads (`fast/src/threads.rt`), and BVH build partitions disjoint `&mut` slices. Proof cost was small.
- Heuristics (SAH partitioning, `fast/src/cuts.rt`) need **no contract**, since a bad partition is only slower. The engine lesson: prove the *meaning* of results, and keep schedulers and heuristics out of proofs (`large.md` item 4).
- The driver (`demo/src/main.rt`) is `#![dialect(Rust)]` with no contract. Only `claim/src/main.rt` carries a whole-program contract.

---

## 6. Proof-generation limits that will bite an ECS or physics engine

- **Step limits:** "Each declaration has a step limit that can't be raised". "One of 3,000 generated functions takes over half of AnTT's step limit". Very large functions and crates can exceed it (`skills/rattle/references/large.md` item 7; REFERENCE "What is missing"). So split crates at about 1,000 lines and keep systems as small functions with named clauses.
- **Whole-crate reproof:** a build reproves an edited crate in full. Many small crates (math, storage, each system) keep iteration fast.
- **Raw pointers mean hand proofs in separation logic** (`rattle/docs/BY_HAND.md`), "much more work". A classic archetype ECS with type-erased byte columns would be all hand proofs. Instead use typed `Vec<T>` per component, `Slot`/`Slots`, indices and `split_at_mut`.
- **Unsupported safe code** (`rattle/compiler/proving/proof-terms/README.md` "What is unsupported"; `rattle/compiler/proving/derivation/README.md` "When you prove by hand"):
  - **`dyn`:** generic methods through `dyn`, opening a `dyn` with lifetimes in its arguments or with supertraits, `dyn` calls under a leveled lock, and total calls through `dyn` with ghost members. Systems as `Box<dyn System>` will hit these, so prefer enums or generics.
  - **Closures:** `map`/`filter` closures needing item facts, closures capturing `&mut`, and many lifetime-bound patterns (`'a: 'r`, `T: 'static` workarounds). The SKILL says "Iterator chains, closures that capture `&mut`, `dyn`, `Cell` and match guards are hard to prove things about. Use `for` loops, generics, `&mut` and plain arms."
  - **Statics:** cells holding references, constants holding cells, raw pointers in statics, tables over 65,536 scalars (large baked lookup tables need care).
  - **Borrow patterns:** overwriting an element while something behind a `&mut` in any element is lent, dropping or matching an enum while something inside is lent, and returning a loan on only one path. Component storage that hands out many `&mut` at once is exactly this.
- **"compiler bug: the proof generated .. doesn't check"** happens for some valid functions, and then you prove `f-by_hand` (REFERENCE "What is missing").
- **Library contracts are thin:** most of `std` is proved safe but has no functional contracts, so claims that depend on iterator outputs or rarer collection methods can't be proved (GUIDE "What is missing").
- **Floats:** NaN goals on every plain operator, as described above.
- **Runtime aborts in proved code:** heap exhaustion (unless you use `try_`), stack overflow, generic type tables or depth limits, and an `Arc` count overflow (REFERENCE "Generic code is compiled once"; `rattle/docs/THREAT_MODEL.md`).

---

## 7. Build risks for this repo

- The rules run the compiler at `<rattle checkout>/rattle/build/rattle`, via the `//:bootstrapped` genrule (`rattle/BUILD.bazel`, label flag `@rattle//bazel:rattle` in `rattle/bazel/BUILD.bazel`). `scripts/fetch-toolchain.sh` installs the pinned compiler there.
- `rattle/tests/outside` is only checked with `bazel build --nobuild`. Rattle registers its Rust toolchain as a `dev_dependency` and builds AnTT from source with rules_rust (`rattle/bazel/antt.bzl`, `@antt_src//:antt`). `bazel test //...` here needs neither Rattle's `rust.toolchain(...)` block nor `--@rules_rust//rust/toolchain/channel=nightly`: it doesn't build AnTT, and the FFI image of `demo/hello:hello_ffi` builds with rules_rust's default stable Rust.
- `tests/outside/.bazelrc` does `try-import %workspace%/../../user.bazelrc`. Ours does `try-import %workspace%/user.bazelrc`, for `--override_module`.
- Crate names are target names, and can't be `core`, `alloc`, `os`, `access`, `heap`, `global` or `std` (std README). Hence `engine_core`.

---

## 8. What an engine in Rattle can realistically do today

**Feasible now (pure Rattle, proved):**
- A deterministic, headless simulation core: integer or fixed-point physics on a grid, tilemaps, collision on AABBs with integer coordinates, cellular automata, pathfinding (BFS/A* over `Vec`, `BinaryHeap`), and an ECS built from typed `Vec<T>` columns plus generational indices in `Slot`/`Slots`. Contracts can state invariants such as "entity indices are in bounds", "positions stay inside the world" and "no tile overlap", and the build guarantees no UB, no overflow and no out-of-bounds access.
- A software rasterizer or ray tracer writing PPM frames to stdout or files, with SIMD (`f32x8`) and `std::thread::join` over disjoint framebuffer bands. The ray tracer shows this can be Embree-class fast.
- A terminal game (ASCII/half-block rendering, ANSI) with a fixed-timestep loop (`Instant`, `sleep`/`clock_nanosleep`, `poll` on stdin). It needs a launcher script for `stty raw -echo`.
- Headless replay and testing: record inputs, re-simulate, and compare state hashes. Determinism is easy because there is no hidden runtime.

**Feasible with caveats:**
- Float physics using `MaybeNan<f32>` or `Simd`, safe but with no NaN guarantees and no functional proofs, or `#![dialect(Rust)]` modules (checked arithmetic, memory-safety proofs only).
- A framebuffer (`/dev/fb0` by `pwrite64`) or a TCP-streamed viewer (frames over a socket to a browser or a tiny native viewer).
- `/dev/input/event*` keyboard input, given permissions and no grab.
- A windowed demo through a C shim over SDL2 (scalar and slice API, no callbacks). Its verdict rests on axioms, and with callbacks it's unproved.

**Not feasible today:**
- GPU APIs (Vulkan/GL) natively, DRM/KMS, Wayland shm, ALSA: all need `ioctl`/`mmap`. Only possible via FFI.
- Embedded assets (`include_bytes!`), hot-reloading code (no process spawn or dlopen), and source-level debugging (no line tables).
- Functional proofs of float physics at scale, unless you invest ray-tracer-level effort.

**Top risks:**
1. Toolchain logistics: a 32 GB bootstrap, and every new module re-checking the logic (~5 min).
2. Proof effort balloons on ECS-style aliasing, `dyn` and closure-heavy code. Mitigate with typed storage, enums over `dyn`, `for` loops, small crates, and proving late.
3. Float NaN goals make physics contracts expensive. Decide early which modules are integer or fixed-point and proved, and which are `MaybeNan`/dialect and only safe.
4. No raw terminal or window natively: the first *playable* demo needs either a launcher script (terminal) or an FFI shim (window).
5. Generic code is compiled once with runtime layout, which has an unknown perf cost on hot ECS loops until `o3`/`whole_program` specializes. Benchmark early.
6. Unproved builds of plain Rattle have no bounds or overflow checks, so iterate in the Rust dialect or prove often.
