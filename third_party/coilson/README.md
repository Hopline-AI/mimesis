# coilson

Source: https://github.com/iluebbe/coilson, the folder `coilson/` at commit `7d95ef46106dbd015ae643afe3d5c097ca1f6acd`.
Copyright 2026 the coilson authors, licensed under the Apache License, Version 2.0 (`LICENSE` and `NOTICE` here are
upstream's). It reads and writes JSON with contracts that coilson's proofs check, and pins the same Rattle commit as
mimesis.

| Here | Upstream |
|---|---|
| `src/`, `specs/`, `proofs/` | unchanged |
| `BUILD.bazel` | modified: public visibility, so that `//tools/json` can depend on it |

Upstream's tests outside the crate (`tests/differential.py`, `tests/refused.py`, the serde comparison) are not
vendored. `//tools/json/tests/suite` runs the JSONTestSuite's `y_` and `n_` cases instead (specs/0010-agent-interface.md,
"Verification"). The glTF importer (specs/0009-assets-schema.md) uses this copy too; there is one per repo.

To update it, copy `coilson/src`, `specs` and `proofs` from the new commit, keep the change to `BUILD.bazel`, and move
the commit here and in `NOTICE`.
