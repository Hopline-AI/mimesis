# Engine architecture compared: what mimesis should copy, and what it should not

Status: research note, written 2026-12-21. Companion to [landscape.md](landscape.md), which
covers versions, licences, the benchmark plan and candidate games; this note is not a repeat of
it. This one goes inside the engines: memory, the frame, tooling, export. It ends with
architecture decisions and an MVP feature cut for mimesis. Engines covered: Godot 4.7/4.8,
Unity 6 (6.6 is current, 6.3 is the LTS), Unreal 5.8, Bevy 0.20, Fyrox 1.0 and Flame (Flutter).
Cells marked *(measure)* are anecdotes or estimates. Our own benchmark must replace them before
we publish anything.

Rattle constraints used throughout come from [rattle-for-engines.md](../rattle-for-engines.md):
no `mmap`, linear types by default, `Slot`/`Slots` for safe pools, hand proofs for raw
pointers, `dyn` and capturing closures that are hard to prove, abort on allocation failure
unless you call the `try_` methods, no `include_bytes!`, no `dlopen`, and only x86-64 Linux.

---

## 1. Memory management

### 1.1 Allocation strategy per engine

| Engine | Who frees gameplay objects | Mechanism | Main hazard |
|---|---|---|---|
| Godot 4 | Engine plus refcount | Every `Object` is manually owned (`free()`, or `queue_free()` for nodes, which defers the free to idle time). `RefCounted` subclasses (Resources, most scripting types) free themselves at count zero. GDScript has no tracing GC. Cycles leak unless broken with `weakref()` ([RefCounted docs](https://docs.godotengine.org/de/stable/classes/class_refcounted.html), [GDQuest](https://www.gdquest.com/library/glossary/reference_counting)) | Orphan nodes that were never added to the tree, and RefCounted cycles |
| Unity 6 | Tracing GC (C#) plus native engine heap | Mono and IL2CPP use the conservative Boehm–Demers–Weiser collector, incremental by default, so marking is split across frames. CoreCLR and Web do **not** support incremental GC ([Unity manual](https://docs.unity.com/en-us/engine/6000.7/manual/analysis/performance-memory/managed-memory/incremental-garbage-collection)). The CoreCLR move (JIT path on the .NET GC, IL2CPP keeping Boehm) is planned around 6.8 ([CoreCLR blog](https://unity.com/blog/engine-platform/porting-unity-to-coreclr), [June 2026 update](https://discussions.unity.com/t/coreclr-scripting-and-serialization-update-june-2026/1723299)) | Per-frame garbage (LINQ, boxing, string concatenation, closures) makes GC spikes. Native `NativeArray` leaks when DOTS code forgets to dispose |
| Unreal 5 | Tracing GC over `UObject`s, manual C++ for everything else | Mark-sweep reachability from roots through reflected `UPROPERTY` pointers. It is normally one stop-the-world pass. **Incremental reachability** (`gc.AllowIncrementalReachability`, a soft time limit of about 2 ms) needs `TObjectPtr` fields, is still experimental and is not fully thread safe ([Epic docs](https://dev.epicgames.com/documentation/en-us/unreal-engine/incremental-garbage-collection-in-unreal-engine)) | A raw `UObject*` that is not a `UPROPERTY` dangles after GC. GC hitches in large worlds, and streamed levels that are never collected ([forum report](https://forums.unrealengine.com/t/gc-with-incremental-reachability-never-destroying-uworld-objects-from-world-partition-streaming/2661346)) |
| Bevy | Rust ownership | The ECS `World` owns all component data in typed columns, and despawn drops it. Assets are `Handle<T>`: strong handles are refcounted, and an asset unloads when the last strong handle drops | Handle leaks (a strong handle stored in a resource keeps the asset alive forever). Archetype fragmentation |
| Fyrox | Rust ownership plus pools | Scene nodes live in a `Pool<T>`, a generational arena. `Handle<T>` is a `u32` index plus a `u32` generation, and borrowing through a stale handle panics, while `try_borrow` returns an error ([fyrox-core pool](https://docs.rs/fyrox-core/1.0.0/fyrox_core/pool/struct.Pool.html), [handle.rs](https://docs.rs/fyrox-core/1.0.0/src/fyrox_core/pool/handle.rs.html)). Resources are refcounted | Stale handles become runtime panics instead of UB |
| Flame | Dart VM generational GC | Components are ordinary Dart objects in a tree. Flutter's GC is generational and tuned for UI churn. In WasmGC builds the browser's collector takes over ([Flutter wasm](https://docs.flutter.dev/platform-integration/web/wasm)) | Allocating `Vector2`s in `update` causes minor-GC churn, and jank on low-end phones |

### 1.2 Frame, arena and pool allocators

- **Unreal** has `FMemStack`/`FMemMark` (a scoped LIFO stack per thread), `TInlineAllocator`
  and the render graph's frame allocator. Rendering commands are allocated linearly per frame
  and freed in bulk.
- **Unity** exposes `Allocator.Temp` (per-frame, freed automatically), `TempJob` (four frames)
  and `Persistent` for native containers. Entities stores components in **16 KiB chunks** per
  archetype, capped at 128 entities per chunk. 100k unique archetypes would allocate more than
  1.5 GB of mostly empty chunks ([Entities 6.5 docs](https://docs.unity3d.com/Packages/com.unity.entities@6.5/manual/performance-chunk-allocations.html)).
- **Godot** uses `PagedAllocator` for RIDs on its servers, and `memnew`/`memdelete` over the
  system allocator elsewhere. It has no user-facing frame arena.
- **Bevy** gives each system `Local<T>` scratch space, `Commands` buffers, and a bump-allocated
  per-frame `Parallel` scratch inside the render app. The table storage is itself a set of
  typed columns ([bevy_ecs storage](https://docs.rs/crate/bevy_ecs/latest/source/src/storage/mod.rs)).
- **Fyrox** has the `Pool<T>` free list described above. **Flame** has no custom allocator, and
  the community answer is object pooling by hand.

### 1.3 Asset streaming and residency

| Engine | Residency model |
|---|---|
| Godot | `ResourceLoader` caches resources by path, with `load_threaded_request` for background loads. No virtual texturing. Mesh LOD is generated at import |
| Unity | Addressables (refcounted bundles, explicit `Release`), texture mipmap streaming with a memory budget, and Entities subscenes streamed as binary |
| Unreal | Zen loader / IoStore: package, bulk and shader data in `.utoc`/`.ucas` containers, with `.pak` kept for loose files ([Zen loader](https://dev.epicgames.com/documentation/en-us/unreal-engine/zen-loader-in-unreal-engine)). World Partition grid streaming, Nanite and virtual texture page streaming |
| Bevy | `AssetServer` loads asynchronously, and an asset stays resident while strong handles exist. No built-in streaming budget |
| Fyrox | Async resource manager, refcounted, unloads when unused |
| Flame | `Images`/`AssetsCache` that you clear yourself |

### 1.4 Idle footprint

| Engine | Empty project, running (desktop) | Small 3D game |
|---|---|---|
| Godot 4 | About 55–120 MB RSS on Linux. On Windows, about 140 MB on D3D12 and about 340 MB on Vulkan were reported for 4.6 ([forum](https://forum.godotengine.org/t/default-memory-usage-concerns-200mb-400mb-for-empty-project/129801)) *(measure)* | 200–500 MB *(measure)* |
| Unity 6 (URP) | 150–300 MB *(measure)* | 400 MB–1 GB *(measure)* |
| Unreal 5.8 | 500 MB–1 GB+ for the default map packaged *(measure)* | 1–3 GB *(measure)* |
| Bevy 0.20 | 60–150 MB, mostly wgpu, the driver and the default plugins *(measure)* | 150–400 MB *(measure)* |
| Fyrox 1.0 | 80–200 MB *(measure)* | 200–500 MB *(measure)* |
| Flame | 80–150 MB, mostly the Flutter engine and Skia/Impeller *(measure)* | Not typical: Flame is 2D |
| **mimesis target** | **< 8 MB** (no GPU driver, no runtime, no reflection tables) | **< 32 MB** (vision budget) |

The GPU driver dominates every GPU engine's baseline. mimesis's CPU framebuffer (640×360 ×
4 B ≈ 0.9 MB, plus depth) has no driver cost. That is an honest win, and it comes with an
honest cost in rendering quality. The 256 MiB `table_space` that Rattle reserves is virtual
and should not count toward RSS until touched. We must verify that.

### 1.5 Common pitfalls, and what mimesis inherits

- GC spikes (Unity, Unreal, Flame): **not applicable**. Rattle has no GC.
- Refcount cycles (Godot `RefCounted`, Bevy strong handles, Rattle `Rc`/`Arc`): avoid `Rc` in
  the engine. Use indices into `Slots`.
- Dangling references (Unreal raw pointers, Godot freed nodes): stale generational handles,
  which proofs can rule out at the call sites that carry a contract.
- Fragmentation (Unity chunks, Bevy archetypes): avoid archetypes entirely (see 2.1).
- **New to Rattle:** allocation failure aborts, generic type tables abort when too deep, and
  stack overflow is a silent trap. Hence the rule: preallocate at load and use the `try_`
  methods on the hot path.

---

## 2. Core architecture

### 2.1 Object model

| Engine | Model | Storage |
|---|---|---|
| Godot | **Scene tree** of `Node`s with inheritance (`Node3D` → `MeshInstance3D`). Heavy work lives in **servers** (`RenderingServer`, `PhysicsServer3D`), reached through opaque RIDs | Nodes are individual heap objects. Servers keep packed arrays |
| Unity | **GameObject + MonoBehaviour** components, plus **Entities** (DOTS) as an opt-in archetype ECS | GameObjects are native objects wrapped in C#. Entities uses archetype chunks |
| Unreal | **Actor + ActorComponent**, a `UObject` reflection hierarchy, plus **Mass** as an archetype ECS (fragments, tags, stateless processors, command buffers) for crowds ([Mass overview](https://dev.epicgames.com/documentation/unreal-engine/overview-of-mass-entity-in-unreal-engine)) | Actors are heap `UObject`s. Mass uses archetype chunks |
| Bevy | **ECS, hybrid storage**: components default to archetype **tables** (columnar, fast iteration). `#[component(storage = "SparseSet")]` opts into sparse sets for cheap insert and remove. Archetypes that differ only in sparse-set components share a table ([bevy_ecs](https://docs.rs/crate/bevy_ecs/latest/source/src/storage/table/mod.rs)). Hierarchy uses `ChildOf`/`Children` relationship components | Type-erased `BlobVec` columns, which is `unsafe` inside |
| Fyrox | **Scene graph** of typed nodes in a `Pool`, with handles as links. Scripts attach to nodes | Generational arena |
| Flame | **Component tree** (FCS): `FlameGame` is the root and `Component`s nest, with mixins for behaviour (`HasCollisionDetection`, `TapCallbacks`) ([Flame docs](https://docs.flame-engine.org/main/flame/game.html)) | Dart object graph |

**Archetype vs sparse set, for Rattle.** An archetype ECS stores type-erased byte columns and
moves rows between tables when components change. In Rattle that means raw pointers and hand
proofs in separation logic. A **sparse set per component type** (`dense: Vec<T>`,
`entities: Vec<Entity>`, `sparse: Vec<u32>` indexed by entity slot) is all typed `Vec`s with
index invariants. That is exactly what Rattle's default tactic and loop invariants handle well.
Iteration over a single component is as fast as archetypes. Multi-component joins iterate the
smallest set and probe the others, which costs a little but is predictable. Add and remove are
O(1) swap-removes. That suits Tidewell's merge/split churn, where archetype moves would be the
hot path.

### 2.2 Main loop and frame phases

| Engine | Phases per frame |
|---|---|
| Godot | Input events → `_physics_process` × N fixed steps (default 60 Hz) followed by the physics step → `_process` (variable, runs after physics in single-threaded mode) → scene-tree notifications → `RenderingServer` draw, optionally on its own thread ([Idle and physics processing](https://docs.godotengine.org/en/stable/tutorials/scripting/idle_and_physics_processing.html)) |
| Unity | Initialization → `FixedUpdate` × N, then internal physics → input events → `Update` → coroutines/animation → `LateUpdate` → render (SRP) → end of frame. Entities runs `SystemGroup`s inside this loop |
| Unreal | Tick groups: `PrePhysics` → `StartPhysics` → `DuringPhysics` → `EndPhysics` → `PostPhysics` → `PostUpdateWork`. Chaos can substep at a fixed rate. The game thread runs one frame ahead of the render thread, which runs ahead of the RHI thread |
| Bevy | `Main` runs `First` → `PreUpdate` (input) → `RunFixedMainLoop` (`FixedFirst`/`FixedPreUpdate`/`FixedUpdate`/`FixedPostUpdate`/`FixedLast`, 0..N times per frame) → `Update` → `PostUpdate` (transform propagation) → `Last`. Then **`ExtractSchedule`** copies data into a separate render `World`, which can run in parallel with the next frame through `PipelinedRenderingPlugin`, except on wasm ([main_schedule.rs](https://docs.rs/crate/bevy_app/0.19.0/source/src/main_schedule.rs), [ExtractSchedule](https://docs.rs/bevy/*/bevy/prelude/struct.ExtractSchedule.html)) |
| Fyrox | Plugin `update` at a fixed dt by default, script `on_update` per node, physics step, then render |
| Flame | Flutter ticker → `update(dt)` over the tree (variable dt) → `render(canvas)` → Flutter raster. No fixed step unless you build one |

**Lesson.** The two ideas worth copying are Godot's and Bevy's *fixed-step loop decoupled from
rendering* and Bevy's *extract* boundary. Extract is a one-way copy of only what the renderer
needs, so the simulation never reads renderer state and the renderer never mutates the
simulation. In mimesis this boundary is also the **proof boundary**: `step` is pure fixed-point
code, while `extract` converts it to `f32` render data that the proofs do not cover.

### 2.3 Threading and job systems

- **Godot**: `WorkerThreadPool` for user tasks, a render thread that can be separated, and
  multithreaded physics (Jolt). Scene-tree access is main-thread only.
- **Unity**: the C# Job System plus the Burst compiler, with a safety system that tracks
  native-container read/write access at runtime. Entities schedules jobs with dependencies.
- **Unreal**: TaskGraph plus `UE::Tasks`, ParallelFor, and separate game, render and RHI
  threads. Mass processors can run in parallel.
- **Bevy**: a multithreaded executor builds a dependency graph from each system's declared data
  access and runs disjoint systems in parallel. That makes ordering implicit unless you
  constrain it, which costs determinism.
- **Fyrox**: mostly single-threaded gameplay. Resource loading and some physics are parallel.
- **Flame**: Dart isolates exist but are not used for the game loop, so it is single-threaded.

**For mimesis:** the simulation is single-threaded and ordered by sorted entity IDs, so
determinism comes by construction. Parallelism lives where proofs make it cheap: the
rasterizer splits the framebuffer into disjoint `&mut` bands with `thread::scope`/`join`, as
the Rattle ray tracer does, and assets load on a thread before play starts.

### 2.4 Reflection and serialization

- **Godot**: `ClassDB` with `_bind_methods`. Every property is introspectable, and that is what
  drives the inspector, `.tscn` serialization and GDScript bindings.
- **Unity**: serialization by field (`[SerializeField]`), YAML or binary assets, and
  `SerializeReference`. Reflection through .NET.
- **Unreal**: UHT (Unreal Header Tool) generates reflection code from `UCLASS`/`UPROPERTY`
  macros. It drives GC, Blueprints, replication, the editor and serialization.
- **Bevy**: `bevy_reflect` (derive `Reflect`, a type registry) drives scenes (BSN), the Remote
  Protocol and inspectors.
- **Fyrox**: `#[derive(Reflect, Visit)]`. `Visit` is a symmetric read/write serializer.
- **Flame**: none. You serialize your own state by hand.

**For mimesis:** Rattle has no procedural macros, so runtime reflection would be hand-written
or generated by `macro_rules!`. The alternative is a **closed, generated component schema**: a
text file listing component names, field names, types and fixed-point ranges, from which a
code generator (a CLI tool, outside the proof) emits Rattle encode/decode functions together
with their round-trip contracts. The same schema feeds MCP tool descriptions and JSON
diagnostics. One source of truth plays the role of `ClassDB`/UHT, and nothing about it is
dynamic at runtime.

### 2.5 Scripting layers and hot reload

| Engine | Scripting | Hot reload |
|---|---|---|
| Godot | GDScript (interpreted VM), C#, GDExtension (C ABI) | GDScript reloads live. C# and GDExtension reload only in part |
| Unity | C# | Domain reload on every script change (seconds). "Enter Play Mode options" skip it |
| Unreal | Blueprints, C++, Verse (UEFN) | Live Coding patches C++ functions. Blueprints recompile in the editor |
| Bevy | Rust only | None in core. Community dylib tools exist, and a system-patching ("subsecond") approach is being tested |
| Fyrox | Rust | Code hot reload through a `dylib` plugin, which needs a special project layout and warns about trait-object vtables and memory corruption ([Fyrox book](https://fyrox-book.github.io/beginning/hot_reloading.html)) |
| Flame | Dart | Flutter stateful hot reload (sub-second), the best in this table |

**For mimesis:** Rattle has no `dlopen` and no process spawn, so code hot reload is impossible.
**Data hot reload** is possible and is the agent-relevant kind: the engine polls (`inotify`)
the text scene, material, preset and tuning files, re-parses them, and applies them at the next
tick boundary. Code changes go through the fast `.dev`/`--unproved` rebuild, then a
restart-and-replay to the same tick. Because the simulation is deterministic, replaying to tick
N amounts to a "hot reload with state kept".

---

## 3. Editor and tooling workflow

### 3.1 How the editor relates to the runtime

- **Godot**: the editor *is* a Godot application (the same binary with the `TOOLS` build flag).
  Export templates are the same engine compiled without tools. `--headless`, `--script` and
  `--export-release` let one binary do everything.
- **Unity**: a closed native editor plus the C# player loop. Play mode runs the game inside the
  editor process. Batch mode (`-batchmode -executeMethod`) supports CI.
- **Unreal**: the editor is a build target (`UnrealEditor`) of the same source tree.
  Commandlets (`-run=cook`, `ResavePackages`) and `BuildCookRun` run headless. A source build
  takes hours.
- **Bevy**: no editor. The scene system (BSN) and Feathers widgets are groundwork. The Bevy
  Remote Protocol (JSON-RPC over HTTP) exposes a running `World`.
- **Fyrox**: FyroxEd is a Fyrox application that hosts the game as a plugin. 1.0 added an export
  CLI.
- **Flame**: no editor. You use Flutter DevTools and IDE hot reload.

### 3.2 Scene and asset formats

| Engine | Scenes | Other assets | Diffable? |
|---|---|---|---|
| Godot | `.tscn` / `.tres` (INI-like text with `ExtResource` IDs and UIDs) or binary `.scn` | Source files plus a `.import` sidecar, with converted data cached in `.godot/imported/` | Yes, mostly. UIDs and sub-resource IDs churn |
| Unity | `.unity`/`.prefab` YAML (force-text mode) plus a `.meta` GUID per file | Library cache that is regenerated on import | YAML diffs, but file IDs make merges painful |
| Unreal | `.umap`/`.uasset`, binary. One File Per Actor helps locking | Everything is binary `.uasset` | No (needs a binary diff tool in the editor) |
| Bevy | BSN (0.19+), Rust-like text and code at once. Formerly RON `.scn.ron` | Raw source assets plus optional `.meta`, with an asset processor writing `imported_assets/` | Yes |
| Fyrox | `.rgs` binary or ASCII (the `Visit` format) | Resource `.options` sidecars | Partly |
| Flame | Code. Tiled `.tmx` maps through a package | Raw PNG and audio | Yes (it is code) |

### 3.3 Import pipelines

Every big engine converts source files (glTF, FBX, PNG, WAV) into an engine-internal cached
form at import time. Godot keeps `.godot/imported`, Unity keeps `Library/`, Unreal stores
`.uasset`s, and Bevy has an optional asset processor. The cache directory is a classic source
of "works on my machine" bugs, and agents have no view into it.

**For mimesis:** use an explicit, deterministic `mimesis import` CLI step. It turns
`assets/src/*.gltf|.obj|.png` into a canonical binary pack in `build/assets/`. The output is
content-addressed (a hash of input plus importer version), its output files are never
committed, and the step is reproducible. The runtime reads only the pack and the text scene
files.

### 3.4 Agent drivability today (Dec 2026)

| Engine | Official agent surface | Community | Headless and CLI fit for agents |
|---|---|---|---|
| Godot | None official | Many MCP servers: `godot-mcp-runtime` (headless edits plus a running-game bridge), `godot-mcp-enhanced` (46 tools), Coding-Solo `godot-mcp`, editor-attached servers ([godot-mcp-runtime](https://mcpservers.org/servers/erodenn/godot-mcp-runtime), [hybridindie/godot-mcp](https://github.com/hybridindie/godot-mcp)) | Good: text scenes, `--headless`. Weak: silently ignored flags, editor-centric import |
| Unity | **Unity MCP**, bundled with the AI Assistant package, open beta since May 2026. Needs Unity 6, a cloud-linked project and a subscription ([Unity blog](https://unity.com/blog/unity-ai-mcp-how-to-get-started)) | Several open-source Unity MCP bridges | The editor must be running. Batch mode is slow to start |
| Unreal | **Unreal MCP** inside the editor, with toolsets and tool search (see landscape.md) | Various | The editor must be running. Binary assets limit what an agent can edit outside it |
| Bevy | None official | `bevy_brp_mcp` launches, inspects and mutates apps over BRP, and `bevy_brp_extras` adds screenshots ([docs.rs](https://docs.rs/bevy_brp_mcp)) | Very good for code (`cargo` JSON diagnostics). Breaking API every release |
| Fyrox | None | Little | Export CLI. Editor-authored assets |
| Flame | None | Flutter's MCP/DevTools tooling applies | Good (code only), and hot reload helps |

The pattern: commercial engines bolt an MCP server onto an editor that must be running, while
code-first engines depend on community bridges. Nobody offers a **headless, deterministic,
stateless-per-call** agent surface where "step N ticks, then return a state hash and a
screenshot" is a single tool call. That is mimesis's opening.

---

## 4. Platform export

### 4.1 How each engine builds per platform

| Engine | Mechanism | Packaging | Shaders per platform | Stripping | Platform layer |
|---|---|---|---|---|---|
| Godot | Prebuilt **export templates** (the runtime without the editor) per platform, plus your data | `.pck`, separate or embedded in the executable | Shaders are transpiled from Godot shading language to SPIR-V/GLSL/MSL. Pipeline caches compile at runtime, with ubershaders since 4.4 | Custom template build: `disable_3d`, module toggles, `optimize=size`, and a "build profile" that strips unused classes ([optimizing for size](https://docs.godotengine.org/en/stable/engine_details/development/compiling/optimizing_for_size.html)) | Its own `OS`/`DisplayServer` per platform (X11/Wayland, Win32, Cocoa, Android, iOS, Web) |
| Unity | Player build per platform. IL2CPP turns C# into C++ and compiles it natively | `data.unity3d`, resource files, AssetBundles/Addressables | Variants compiled per graphics API at build time. Variant stripping is the main build-time and size lever | Managed stripping (Minimal/Medium/High, plus `link.xml` and `[Preserve]` for reflection) and engine-module stripping under IL2CPP ([Unity docs](https://docs.unity.com/en-us/engine/current/manual/programming-environment/script-compilation/managed-code-stripping/configure)) | Its own native platform layer, and console SDKs under NDA |
| Unreal | **Cook** (convert assets to target formats) → **stage** → **package** through `BuildCookRun` (UAT) | IoStore `.utoc`/`.ucas` plus `.pak` ([Zen loader](https://dev.epicgames.com/documentation/en-us/unreal-engine/zen-loader-in-unreal-engine)) | DDC-cached shader permutations per RHI (D3D12, Vulkan, Metal). Often the slowest part of a build | Module and plugin exclusion, Shipping config | `FPlatformMisc`/`FGenericPlatform*` HAL, and console platform extensions under NDA. **No web target** since UE4.24. Pixel Streaming instead ([forum](https://forums.unrealengine.com/t/ue5-export-to-html5/1625616/2)) |
| Bevy | `cargo build --target …`. The Bevy CLI adds `bevy build web` | One executable plus an `assets/` folder (or embedded) | WGSL/WESL through naga, which translates to SPIR-V/MSL/HLSL/GLSL at runtime | Cargo features (`default-features = false`), LTO, `opt-level="z"`, `wasm-opt` ([Bevy CLI web](https://thebevyflock.github.io/bevy_cli/cli/web.html)) | winit plus wgpu, with gilrs for gamepads and cpal for audio |
| Fyrox | Export CLI and editor export (1.0) | Executable plus data | GLSL at runtime | Cargo features | winit plus glow (OpenGL / GLES / WebGL2) |
| Flame | `flutter build linux/windows/macos/apk/ipa/web` | Flutter bundle | Impeller precompiles shaders, and Skia is the fallback | Dart tree shaking. Web: dart2wasm needs WasmGC ([Flutter wasm](https://docs.flutter.dev/platform-integration/web/wasm)) | The Flutter embedder per platform |

### 4.2 Web specifically

- **Godot**: wasm via Emscripten, WebGL2 only (Compatibility renderer, no WebGPU yet). Since
  4.3 a no-threads build avoids needing `SharedArrayBuffer` and COOP/COEP headers
  ([Godot blog](https://godotengine.org/article/progress-report-web-export-in-4-3/),
  [docs](https://docs.godotengine.org/en/4.6/tutorials/export/exporting_for_web.html)). The
  engine wasm alone is tens of MB before compression *(measure)*.
- **Unity**: Emscripten plus IL2CPP. WebGPU reportedly left experimental in 6.6 but stays off by
  default, with WebGL2 as the default API ([AlternativeTo](https://alternativeto.net/news/2026/9/unity-6-6-adds-webgpu-build-analysis-and-coreclr-prep/),
  [Unity 6.3 docs](https://docs.unity3d.com/Manual/WebGPU-enable.html)). No incremental GC on
  web.
- **Bevy**: wasm-bindgen with WebGL2 by default or WebGPU. Builds are about 15–30 MB, and about
  12 MB with aggressive trimming ([cheatbook, outdated](https://bevy-cheatbook.github.io/platforms/wasm/size-opt.html),
  [Bevy + WebGPU](https://bevy.org/news/bevy-webgpu/)). No pipelined rendering on wasm.
- **Unreal**: none.

### 4.3 What a minimal export looks like

| Engine | Minimal desktop export *(measure)* |
|---|---|
| Godot | Custom size-optimized template with 3D disabled: under 20 MB. Stock template: about 70–100 MB |
| Unity | IL2CPP with High stripping, empty scene: about 20–40 MB on Linux |
| Unreal | Shipping, empty map, no starter content: 100–200 MB+ |
| Bevy | `default-features = false`, LTO, strip: a few MB headless, 10–30 MB with rendering |
| Fyrox | 10–30 MB |
| Flame | 15–25 MB on Linux (the Flutter engine dominates) |
| **mimesis** | **< 2 MB** stripped binary plus the asset pack, dynamically linked to `libSDL3.so` (about 2–3 MB, a system package on most distros) |

### 4.4 What mimesis should do about platforms

Rattle emits x86-64 Linux ELF only. Every non-Linux target therefore needs a different path
for the *engine core*, not only for the platform layer. Recommended layering:

1. **One shim interface, defined once, owned by mimesis.** `platform/shim.h` is a C ABI of
   scalars and slices with no callbacks (callbacks force `proved = False`):
   `plat_open(w,h,flags)`, `plat_poll(events_out: &mut [u8]) -> n` (fixed-size tagged event
   records, so no `SDL_Event` union crosses FFI), `plat_present(px: &[u32], w, h)`,
   `plat_audio_queue(samples: &[i16]) -> queued`, `plat_time_ns()`, `plat_read_file`, and
   `plat_close()`. Audio is **pushed** (`SDL_PutAudioStreamData`), not pulled through a
   callback. The engine never names SDL. Its size is tracked, as the vision requires.
2. **Phase 1, Linux native (MVP):** shim implementation `shim_sdl3.c` over SDL3 (window,
   present by streaming texture, keyboard, mouse and gamepad, audio stream). Plus
   `shim_headless.c`, which writes PPM/PNG, reads a replay file for input and discards audio.
   That is the CI and agent target, and it needs no display.
3. **Phase 2, Windows, macOS and web.** Running the Linux binary under WSLg or in a container is
   fine for developers and wrong for players. The realistic options, in order of preference:
   - **wasm as the portability layer.** If a Rattle wasm backend exists (the open question in
     the vision), compile the engine core to wasm32, with the shim functions as **wasm
     imports**. Then (a) in the browser, a small JS host implements the imports with canvas
     `putImageData` and WebAudio; and (b) on Windows and macOS a **native host** (wasm2c or
     wasmtime plus the same `shim_sdl3.c`) runs the same `.wasm`. One verified-source artifact
     then runs everywhere. Wasm with integer-only simulation is deterministic, so replays stay
     bit-identical across hosts. The cost: the wasm backend is outside Rattle's verified
     compiler, so the claim becomes "proved source, unverified codegen" on those targets, and
     the docs must say so. CPU rasterizer speed under wasm SIMD128 is roughly 1.5–3× slower than
     native AVX2 *(measure)*.
   - **A cross-target later.** If Rattle gains aarch64 or another OS ABI, only the shim
     recompiles. Keeping every OS call behind the shim (no direct `std::os::linux` use outside
     `platform/`, except clock and file IO, which also go through the shim) makes this a
     relink, not a port.
   - **SDL3 covers every host we would want** (Windows, macOS, Linux, iOS, Android,
     Emscripten), so the C side of the shim needs no rewrite per platform
     ([SDL3 platforms](https://wiki.libsdl.org/SDL3/SupportedPlatforms)). We present a CPU
     framebuffer, so SDL_GPU's backend coverage, including the uncertain WebGPU one, does not
     matter to us.
4. **Never:** consoles (NDA SDKs, no Rattle target) and mobile until a wasm or ARM path exists.
   Never a GPU backend in the MVP.
5. **Packaging:** `mimesis package` produces `game/` containing the binary, `assets.pack`,
   `scenes/*.txt` and, optionally, a bundled `libSDL3.so` with an rpath of `$ORIGIN`. Also a
   `.tar.zst` and an AppImage. With no shaders, the "shader compilation per platform" step does
   not exist. Code stripping comes from `whole_program = True` plus `o3`.

---

## 5. Feature checklist for mimesis

Legend: **MVP** = needed for the first small, original 3D demo (one level, a third-person or
top-down camera, a few dozen to a few thousand entities, a style preset, sound, replays).
**Post** = after the MVP. **Out** = not planned.

| Subsystem | Cut | Reasoning |
|---|---|---|
| Fixed-point math (Q16.16 scalar, vec3, quat, mat4, `isqrt`, LUT trig) | MVP | The simulation's determinism and overflow proofs rest on it |
| Float/SIMD math for rendering (`f32x8`, `MaybeNan`) | MVP | The rasterizer needs speed, not proofs of value |
| ECS (sparse set per component, generational `Entity` in `Slots`) | MVP | Typed `Vec`s only, so it is provable. O(1) add and remove for churn |
| Transforms and hierarchy (parent component, propagation in sorted order) | MVP | Needed for attached props and the camera rig. Kept shallow (depth ≤ 8) for proofs |
| Camera (perspective, follow/orbit rig from the preset) | MVP | One camera, driven by the preset, so agents do not invent framing |
| Mesh and material (indexed triangles, flat or vertex colour, one texture, preset palette) | MVP | Enough for a stylised low-poly look |
| Lighting (one directional light plus ambient, Lambert, optional hemisphere; no shadows, or a blob shadow) | MVP | Fits a CPU budget at 640×360. Real shadows are expensive |
| Rasterizer (tiled, SIMD, z-buffer, perspective-correct UVs, banded threads) | MVP | It is the renderer |
| Post FX (dither, palette quantise, fog) | MVP (fog, dither) / Post (rest) | Cheap, and they carry the "not sloppy" look |
| Asset import: OBJ, glTF 2.0 (meshes, node hierarchy, skins later), PNG | MVP (OBJ, glTF static, PNG) | glTF is the agent-friendly interchange format. A proved PNG/inflate decoder is a strong demo |
| Animation: tweens and keyframed transforms | MVP | Doors, pickups and camera moves. Deterministic in fixed point |
| Animation: skeletal skinning | Post | glTF skins plus CPU skinning is real work. Not needed for a stylised demo |
| Physics: AABB/sphere/capsule collision, grid broadphase, kinematic character controller | MVP | Fixed point and provably overflow-free. The demo needs walking and colliding |
| Physics: rigid-body dynamics with rotation and stacking | Post | Solver complexity, and float pressure |
| Audio: mixer (fixed-point, N voices), WAV decode, pushed to the shim | MVP | Sound sells a demo. Mixing is pure and testable |
| Audio: OGG/Opus decode, 3D positional audio, DSP | Post | Decoder size and proof cost |
| Input mapping (actions from a text file; keyboard, mouse, gamepad; recorded into replays) | MVP | Replays are the agent's test harness |
| UI and text (bitmap font, HUD labels, simple menus, immediate mode) | MVP (HUD, title/end screen) / Post (layout, widgets) | The demo needs a score, a timer and a menu |
| Save/load (text scene round-trip, binary snapshot with a proved round-trip) | MVP | Pillar 1 (text assets) and pillar 4 (proved serialization) |
| Replay and state hash | MVP | The core of agent testing and determinism claims |
| Scripting/gameplay layer (game code as a Rattle crate of systems; data-driven tuning in text) | MVP | No VM. Systems are small functions ordered in an explicit schedule list |
| Embedded scripting VM (Lua/Wasm-in-engine) | Out | Unverifiable surface. Agents write Rattle directly |
| Code hot reload | Out | No `dlopen` in Rattle. Data hot reload plus replay-to-tick replaces it |
| Data hot reload (`inotify` on scenes, presets, tuning) | MVP | The fastest agent loop |
| Particles (CPU, fixed pool, deterministic spawn) | MVP (simple) | Cheap juice. Pooled in `Slots` |
| Navigation (grid A*/flow field) | Post | Not needed unless the demo has AI chasers. Easy to prove later |
| Navmesh generation | Out | Large, and not needed at this scale |
| Networking (lockstep over TCP, using determinism) | Post | The best showcase for proved determinism, but not the first demo |
| Networking (client-server replication, rollback) | Out | A product feature, not research |
| Profiling (per-phase timers, JSON budget reports, `perf`-friendly symbols) | MVP | Budgets are enforced by the gate (pillar 2) |
| Debug draw (lines, AABBs into the framebuffer) and screenshot tool | MVP | Agents need visual feedback through MCP |
| MCP server and CLI (scene edit, step, screenshot, replay, budgets) | MVP | Pillar 1. It is the editor |
| Packaging (`mimesis package` for Linux tarball/AppImage) | MVP | A playable build is the deliverable |
| Web/Windows/macOS export (wasm host) | Post | Depends on a Rattle wasm backend (4.4) |
| GPU renderer, PBR, GI | Out | No GPU story in Rattle, and out of scope by vision |
| Localisation, accessibility settings, mod support | Post / Out | Not needed for a research demo |
| Visual editor | Out | By vision. A read-only viewer at most |

---

## 6. Recommended mimesis architecture (summary of decisions)

1. **ECS**: sparse set per component type, `Entity = (index: u32, generation: u32)` stored in
   `Slots`, no archetypes, no type erasure, no `dyn System`. The schedule is an explicit,
   ordered `enum`/list of system functions. Iteration follows ascending entity index, so order
   is defined by contract.
2. **Frame phases**: `poll input (shim) → record to replay → fixed step × N at 60 Hz
   [input→actions, gameplay systems, physics, transform propagation, events] → extract (fixed
   → f32 render list, interpolated by the accumulator alpha) → rasterize (banded threads) →
   present (shim) → audio mix/push`. Only the fixed step is in the proved deterministic core.
   Extract is the one-way boundary, as in Bevy.
3. **Memory**: everything is sized at level load (component capacities from the scene file,
   `try_reserve` once). A per-frame `bump` arena holds render lists and scratch, reset each
   frame. `Slots` pools hold particles and entities. No `Rc`/`Arc` in the core. No allocation
   in `step`, enforced by a test and ideally by contract. The target is under 32 MB RSS.
4. **Data**: a generated component schema gives text scene IO, binary snapshots with proved
   round-trip, MCP tool schemas and JSON diagnostics from one source. A deterministic
   `mimesis import` produces a content-addressed asset pack.
5. **Platform**: one callback-free C shim interface (`shim.h`), with `shim_sdl3.c` for the Linux
   MVP and `shim_headless.c` for CI and agents. Later, wasm32 (if the backend proves viable)
   with the same shim as wasm imports, hosted by JS in the browser and by a wasm2c/wasmtime +
   SDL3 host on Windows and macOS.
6. **MVP features**: fixed-point math, sparse-set ECS, hierarchy, camera rig, mesh/material,
   directional plus ambient lighting, SIMD tiled rasterizer with fog and dither, OBJ/glTF
   (static)/PNG import, tweens, AABB/sphere/capsule collision plus character controller,
   fixed-point audio mixer with WAV, input action mapping, bitmap-font HUD, save/load plus
   replay plus state hash, data hot reload, simple pooled particles, profiling budgets, debug
   draw and screenshots, MCP/CLI, and Linux packaging.
