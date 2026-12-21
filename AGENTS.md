# Working on mimesis

mimesis is an experimental, agent-native 3D game engine written in [Rattle](https://github.com/anthropics/rattle), Anthropic's verified Rust-like language. It is research, not a product. Its pillars, in priority order, are in [specs/0001-vision.md](specs/0001-vision.md): **agent-native**, **fast and tiny**, **not sloppy**, **verified**.

## Before you write code

Rattle is not Rust, and AnTT is not Lean or Agda. Read the matching skill first; both are vendored in `.claude/skills/`.

| To write | Read |
|---|---|
| Rattle code, contracts or proofs (`.rt`, `specs/` inside a crate, `proofs/`) | `.claude/skills/rattle/SKILL.md`, then [docs/rattle-for-engines.md](docs/rattle-for-engines.md) |
| AnTT definitions or proofs (`.antt`) | `.claude/skills/antt/SKILL.md` |
| A new subsystem | its spec in [specs/](specs/README.md), then [docs/prior-art.md](docs/prior-art.md): port before you invent |
| Benchmarks or comparisons | [specs/](specs/README.md) benchmark spec and [docs/comparison/landscape.md](docs/comparison/landscape.md) |

You need a Rattle toolchain to build anything: [docs/BUILDING-RATTLE.md](docs/BUILDING-RATTLE.md). `scripts/rattle-env.sh` tells you whether you have one. **Never start a Rattle bootstrap yourself**: it takes hours and 32 GiB of RAM.

## Layout

| Path | What |
|---|---|
| `specs/` | The source of truth. Numbered design specs; every issue links to one |
| `engine/<crate>/` | Engine crates: `src/*.rt`, `proofs/*.antt`, `BUILD.bazel`. One crate per subsystem, under ~1,000 lines each (AnTT's step limit) |
| `platform/` | The only unverified code: the C shim for window, input and audio, behind FFI |
| `tools/` | Agent-facing tools: the `mimesis` CLI and MCP server |
| `games/` | Games built on the engine, including the MVP demo |
| `bench/` | The benchmark harness and the same game in other engines for comparison |
| `docs/` | Guides, research, and `docs/decisions/` (ADRs) |
| `scripts/` | `gate.sh` (definition of done), `ci-local.sh` (the CI job, locally), toolchain helpers |
| `third_party/` | Upstream Rattle projects as git submodules, pinned to a commit. Read and build on them; don't edit them in place |

## Rules

- **The gate decides done**: `scripts/gate.sh`. CI runs it. Don't call work done because it "looks right".
- **Proved by default.** Engine crates build with proofs. `--unproved` is for local sketching only and never lands. Unverified code lives only in `platform/` and `bench/`, and each FFI function's contract is written down in its spec.
- **Deterministic simulation.** Simulation code uses fixed-point integers, never `f32`/`f64`. Floats and SIMD are allowed in rendering only.
- **Agents first.** Every engine feature is reachable headless through the CLI/MCP, emits JSON diagnostics, and is testable without a window. A feature that only works with a human at a screen is not done.
- **Budgets are tests.** Binary size, startup time, frame time and memory budgets live in `bench/budgets.toml`; a PR that exceeds one fails the gate.
- **Port before you invent.** Check [docs/prior-art.md](docs/prior-art.md) and `third_party/`. Ported or vendored code keeps its licence header and gets a line in `NOTICE` naming the source repo and commit.
- **Third-party code lives in `third_party/<owner>__<repo>/` as a git submodule** (`git submodule add <url> third_party/<owner>__<repo>`, then pin the commit). Run `git submodule update --init --recursive` after cloning. Changes to upstream code go upstream or into a mimesis crate that wraps it, never into the submodule.
- **Run `scripts/ci-local.sh` before pushing** (or install it as a pre-push hook with `--install`). It runs the same gate, main-sync and diff-guard steps as CI.
- **Specs change only in owner PRs.** If an issue conflicts with its spec, stop and report; don't edit `specs/` on a harness branch.
- **Every new source file starts with the licence header**: `Copyright 2026 Hopline Private Limited` and `SPDX-License-Identifier: AGPL-3.0-or-later`, as comments in the file's syntax. Ported files keep their original header and add `Modified by Hopline Private Limited`.
- **No AI attribution** in commits or PRs: no `Co-Authored-By`, no "Generated with" lines, no session links.
- Don't edit `.claude/skills/rattle` or `.claude/skills/antt`; they are synced from upstream by `scripts/sync-rattle-skills.sh`.

## Where to stop and ask

Stop and report (on the issue, or to the person you work with) instead of improvising when:
- a proof obligation needs an axiom, `admit`, or `proved = False` outside `platform/`;
- a change needs a new FFI function, a new dependency, or a Rattle revision bump;
- a budget in `bench/budgets.toml` would have to be raised;
- the spec is ambiguous in a way that changes scope.
