<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.png 1x, docs/assets/banner-dark@2x.png 2x">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/banner-light.png 1x, docs/assets/banner-light@2x.png 2x">
  <img alt="mimesis: an agent-native 3D game engine, written in a language that proves itself. Rembrandt's Aristotle with a Bust of Homer, resolving into pixels." src="docs/assets/banner-dark.png" width="100%">
</picture>

mimesis is an experiment by [Hopline](https://github.com/Hopline-AI): what does a game engine look like when it is built for AI agents, and written in [Rattle](https://github.com/anthropics/rattle), a Rust-like language whose compiler proves memory safety down to the machine code?

> [!WARNING]
> Research project. Nothing here is production-ready, Rattle itself is a research preview, and the APIs will change every week.

## Pillars

1. **Agent-native.** The engine ships an MCP server and a CLI. Agents create scenes, step a deterministic simulation, take screenshots, replay inputs and read structured diagnostics, all headless.
2. **Fast and tiny.** Binary size, startup time, frame time and memory are hard budgets that CI enforces, measured against Godot, Unity, Unreal and Bevy.
3. **Not sloppy.** Style presets, golden-image tests and a review skill keep agent-made games looking designed.
4. **Verified.** The engine core is proved free of undefined behaviour. The only unproved code is a small, audited platform shim.

See [specs/0001-vision.md](specs/0001-vision.md) for the full picture and [the roadmap](https://github.com/Hopline-AI/mimesis/milestones).

## Status

Day zero: scaffolding, specs and the backlog. Follow the [issues](https://github.com/Hopline-AI/mimesis/issues).

## Get started with your own Claude Code

Clone with submodules (`git clone --recurse-submodules https://github.com/Hopline-AI/mimesis`), open Claude Code in it, and paste this:

```text
I'm joining mimesis. Read README.md, AGENTS.md, specs/README.md and docs/BUILDING-RATTLE.md, then:
1. Check my machine: OS and CPU (Rattle needs x86-64 Linux with AVX2; on a Mac, follow the Mac section
   of docs/BUILDING-RATTLE.md), RAM, bazel (bazelisk), g++, python3, zstd, gh auth, node, jq, tmux. Tell me what's missing
   and how to install it, but ask before installing anything.
2. Get the Rattle toolchain: clone anthropics/rattle next to this repo at the commit in RATTLE_REV and
   fetch the prebuilt compiler as the doc describes. Never start a bootstrap without asking me.
3. Install the Ergane harness for this repo: `claude plugin install ergane@ergane-harness --scope project`.
4. Run scripts/ci-local.sh --install (the CI job locally, also as a pre-push hook) and show me the result.
5. Show me the open issues assigned to me (`gh issue list --assignee @me`), then the unassigned
   agent-ready ones whose dependencies are closed, and suggest what I should pick up first.
Don't push anything or comment on issues without asking me.
```

Then work an issue by hand with Claude Code, or let [Ergane](https://github.com/2002Bishwajeet/ergane) run agents on `agent-ready` issues:

```text
/ergane:implement <epic#> --dry        # what is ready and why the rest isn't
/ergane:implement <epic#> --loop --until 07:30
```

## How we work

- **Specs first.** Every subsystem has a spec in [`specs/`](specs/README.md). Specs become epics; epics become issues that follow [Ergane's issue contract](.github/ISSUE_TEMPLATE/agent-task.md).
- **The gate decides done.** `scripts/gate.sh` runs on CI for every PR. The lander merges green PRs.
- **Port before you invent.** [docs/prior-art.md](docs/prior-art.md) maps each subsystem to existing Rattle code we can reuse.
- Agent rules live in [AGENTS.md](AGENTS.md) (and `CLAUDE.md`, which imports it).

## Layout

```
specs/      design specs, the source of truth
engine/     engine crates (proved Rattle)
platform/   the only unverified code: window/input/audio shim
tools/      mimesis CLI and MCP server
games/      games built on mimesis, including the MVP demo
bench/      benchmarks and the same game in other engines
docs/       guides, research, decisions
```

## Licence

Copyright © 2026 Hopline Private Limited. Licensed under the [GNU AGPL-3.0](LICENSE); third-party material is listed in [NOTICE](NOTICE).

Banner: Rembrandt, Aristotle with a Bust of Homer (1653), The Metropolitan Museum of Art, public domain (Open Access).
