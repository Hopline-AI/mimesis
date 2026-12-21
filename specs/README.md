# Specs

Every piece of mimesis starts as a spec here, is broken into GitHub issues, and is built by people or agents working those issues.

```
spec (specs/NNNN-*.md)  →  epic issue  →  sub-issues (Ergane issue contract)  →  PRs  →  spec Status: Implemented
```

## Rules

- One file per spec: `specs/NNNN-short-slug.md`, numbered in order. Copy [`0000-template.md`](0000-template.md).
- Every spec has the header block and every section from the template. `scripts/check-specs.sh` (part of the gate) enforces this.
- `Status` moves through `Draft → Accepted → Implemented`, or ends at `Superseded by NNNN` or `Rejected`.
- Only an **owner PR** may change an `Accepted` spec. Agents on harness branches may not edit `specs/`: if an issue turns out to conflict with its spec, the agent stops and reports (it's a STOP condition in every issue).
- Every issue's `## Goal` links to its spec section. Every epic links to its spec.
- Decisions that cut across specs (toolchain bumps, licence calls, architecture pivots) go to [`../docs/decisions/`](../docs/decisions/) as short ADRs.

## Writing a new spec with Claude Code

```
Read specs/README.md and the specs that mine depends on. Draft specs/NNNN-<slug>.md from the template for: <idea>.
Ask me about anything that changes scope. Then propose the epic and its sub-issues in the Ergane issue contract,
and file them only after I approve them.
```

## Index

| # | Spec | Status |
|---|---|---|
| 0001 | [Vision and scope](0001-vision.md) | Accepted |
| 0002 | [Engine architecture](0002-architecture.md) | Accepted |
| 0003 | [Toolchain and CI](0003-toolchain-ci.md) | Accepted |
| 0004 | [Maths: fixed point and f32x8 lanes](0004-math.md) | Accepted |
| 0005 | [ECS, scenes and the app loop](0005-ecs-scene.md) | Accepted |
| 0006 | [Racer simulation](0006-sim-physics.md) | Accepted |
| 0007 | [Render command generation and audio mixing](0007-render-audio.md) | Accepted |
| 0008 | [Platform layer and GPU backend](0008-platform.md) | Accepted |
| 0009 | [Component schema, asset import and track files](0009-assets-schema.md) | Accepted |
| 0010 | [Agent interface: CLI, MCP server, diagnostics, Claude Code plugin](0010-agent-interface.md) | Accepted |
| 0011 | [Quality guardrails: presets, golden images, review](0011-quality-guardrails.md) | Accepted |
| 0012 | [Benchmarks and engine comparison](0012-benchmarks.md) | Accepted |
| 0013 | [Gilt Coast, the flagship racer](0013-game-racer.md) | Accepted |
| 0014 | [Showcase and Twitter/X launch](0014-showcase-launch.md) | Accepted |
