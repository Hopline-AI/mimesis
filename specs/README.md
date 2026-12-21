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
