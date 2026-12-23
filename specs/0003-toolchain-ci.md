# 0003: Toolchain and CI

- Status: Accepted
- Owner: @Kranium2002
- Epic: #3
- Depends on: 0001, 0002

## Summary

Give every contributor, agent and CI job the same Rattle compiler in minutes instead of a 4–6 hour bootstrap: a pinned, sha256-verified prebuilt of `anthropics/rattle@3237c14`, fetched by `scripts/fetch-toolchain.sh` into `../rattle/rattle/build/rattle`; a `scripts/doctor.sh` that says what is missing; a CI gate that fetches and verifies the toolchain, keeps a Bazel disk cache that fork PRs can only read, and fails when Rattle is missing (`MIMESIS_REQUIRE_RATTLE=1`). The first real proved build of `engine/core` and `demo/hello` lands here (issue `A-RATTLE-BUILD`), and every Rattle issue in the backlog depends on it. Later we reproduce the reference hash ourselves on a free runner, publish our own `toolchain-<rev>` release, document the Mac path, and write down how to bump `RATTLE_REV`.

## Motivation

Nothing in the engine can be built, proved or benchmarked until a compiler exists on the machine. Rattle has no binary releases; the bootstrap needs 32 GiB and hours (docs/BUILDING-RATTLE.md). About ten independent bootstraps of 3237c14 produce the same binary, sha256 `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0` (docs/prior-art.md §3.1), so any prebuilt whose *extracted binary* matches that hash is as trustworthy as one we built ourselves. Today the gate silently skips Rattle (`scripts/gate.sh`), and `engine/core` and `demo/hello` have never been compiled. This spec serves "verified" (the gate really proves), "agent-native" (agents get a toolchain with one command and a JSON doctor report) and "fast" (cached proofs keep CI under the 6 h free-runner limit).

## Design

### Pins: `toolchain/pins.tsv`

One file, tab-separated, read by every script. A row per (revision, source); comment lines start with `#`.

```
# rev	binary_sha256	source	archive_url	archive_sha256	member	notices
3237c1496bb7566637d2bacf51c67d8c984d4e56	f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0	mimesis	https://github.com/Hopline-AI/mimesis/releases/download/toolchain-3237c1496bb7/rattle-3237c1496bb7-x86_64-linux.tar.zst	-	rattle	notices/
3237c1496bb7566637d2bacf51c67d8c984d4e56	f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0	abreto	https://github.com/Abreto/rattle-prebuilt/releases/download/build-3237c1496/rattle-3237c1496-x86_64-linux.tar.zst	fcec0b030477421eee3fcfed62a8ffec79705e6d007699c8fb0bc8937a4d7d55	rattle	notices/
3237c1496bb7566637d2bacf51c67d8c984d4e56	f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0	cs21b043	https://github.com/CS21B043/rattle-bench/releases/download/rattle-3237c1496/rattle-3237c1496-x86_64-linux.tar.zst	05c736b843a8db2713e532f3c047bb35ba4d3f7d05e24341dc5c36dc4b74af8d	rattle-3237c1496-x86_64-linux/rattle	rattle-3237c1496-x86_64-linux/LICENSE,rattle-3237c1496-x86_64-linux/NOTICE
```

Sources are tried in file order. Our own release is first; until it exists its download 404s and the script moves on. `archive_sha256 = -` skips the archive check; the binary check is never skipped. The two third-party rows were checked on 2026-12-21: both archives match their pinned hash and both extracted binaries hash to f33002fb (Abreto: compiler-only, two Debian 12 bootstraps; CS21B043: `BUILD-INFO.txt` reports one bootstrap of 239 minutes on a 4-core, 15 GiB machine whose kernel string is `-aws`, so it may not have been a free GitHub runner). Not used, per prior-art §3.2: rattleup, martinshane and rattle-tools `full` (bundled proof results), Decryptu (may include caches), dvelkow (modified flags, hash can't be checked), ngmisl (MITNC, excluded). `toolchain/pins.tsv` joins `RATTLE_REV` in `[diff_guard] protected` and `[resources] toolchain` (owner chore A-9).

### `scripts/fetch-toolchain.sh`

```
scripts/fetch-toolchain.sh [--with-source] [--dest DIR] [--source NAME] [--force]
```

- Reads `RATTLE_REV`, selects the rows for that revision (env `MIMESIS_TOOLCHAIN_PINS` overrides the file, for tests).
- Destination: `--dest`, else `${RATTLE_SRC:-$root/../rattle}/rattle/build/rattle`. If the destination already hashes to the pin, it prints `ok <path>` and exits 0 without network access (unless `--force`).
- `--with-source`: if `$RATTLE_SRC` has no `.git`, `git clone --filter=blob:none https://github.com/anthropics/rattle` and check out `RATTLE_REV`; if it is at another commit, exit 2 with the `scripts/rattle-env.sh` message. Never resets a checkout that has local changes.
- For each row: `curl -fsSL --retry 3` into `mktemp -d`; verify the archive hash unless `-`; extract **only** `member` and the `notices` paths (`tar --zstd -xf ARCHIVE -C TMP MEMBER NOTICES…`), so no proof cache, Bazel output or AnTT cache can ride along; `sha256sum` the binary; on match, `install -m 0755` it to the destination and copy the notices to `<dest dir>/rattle-notices/` (Apache-2.0 §4 requires keeping them with the binary). On mismatch, print both hashes and the source, delete the temp dir, and try the next row.
- Exit codes: 0 installed or already present; 2 usage or checkout problem; 3 at least one source served a binary with the wrong hash and none matched; 4 no source reachable. Last line on success: `installed rattle <sha256> from <source> -> <dest>`.
- Needs only bash, curl, tar with zstd, sha256sum and git. `shellcheck` clean.
- Test: `scripts/tests/fetch-toolchain-test.sh` builds two local `.tar.zst` fixtures (one good, one with a wrong binary) under `mktemp -d`, a pins file with `file://` URLs, and checks: good → exit 0 and the binary installed; bad-only → exit 3 and nothing installed; bad then good → exit 0 from the second row; rerun → `ok` with no download.

### `scripts/doctor.sh`

`scripts/doctor.sh [--json]` runs every check and never stops at the first failure. Each check is `ok`, `warn` or `fail`:

| id | fail when | warn when |
|---|---|---|
| `arch` | `uname -m` ≠ `x86_64` | running under Rosetta or another emulator (`/proc/sys/fs/binfmt_misc/rosetta` exists, or `/proc/cpuinfo` vendor is `VirtualApple`) |
| `avx2` | no `avx2` flag in `/proc/cpuinfo` | |
| `memory` | `MemTotal` < 12 GiB | < 16 GiB, or no swap with < 24 GiB |
| `disk` | < 10 GiB free under the repo | < 20 GiB |
| `bazel` | no `bazel` on PATH | `bazel --version` ≠ `.bazelversion` (bazelisk resolves it; plain Bazel doesn't) |
| `cc` | no `gcc` or `cc` | |
| `rattle_src` | no checkout at `$RATTLE_SRC`, or not at `RATTLE_REV` | local changes in the checkout |
| `rattle_bin` | binary missing or sha256 ≠ pin | |
| `override` | | `RATTLE_SRC` set but `user.bazelrc` lacks `--override_module=rattle=…` |
| `sdl3`, `vulkan`, `glslang` | | missing (needed only for `platform/`, spec 0008); hint `scripts/fetch-sdl3.sh` / `apt install mesa-vulkan-drivers glslang-tools` |

Human output is one line per check plus a fix hint. `--json` prints `{"ok":bool,"checks":[{"id":…,"status":…,"detail":…,"hint":…}]}` for agents. Exit 1 if any check fails. `scripts/rattle-env.sh` stays the fast yes/no used by the gate.

### CI

`scripts/ci-setup.sh` (called from `.github/workflows/ci.yml`, so a local run and CI do the same thing):
1. Refuse unless `RUNNER_OS=Linux` and `RUNNER_ARCH=X64`.
2. Add swap: up to 16 GiB at `/mnt/mimesis-swap`, shrunk to leave 12 GiB free on `/mnt` (proving the standard library can exceed a 16 GiB runner; pattern from CS21B043/setup-rattle, reimplemented). Bazel's output base also goes to `/mnt` (`startup --output_base=/mnt/mimesis-bazel` in `user.bazelrc`), because the runner's root disk has only about 14 GB free.
3. `apt-get install` the packages listed in `scripts/ci-packages.txt` (one per line; spec 0008 appends SDL3 build deps, `glslang-tools`, `spirv-tools`). Mesa (`mesa-vulkan-drivers`, the lavapipe ICD) is installed separately by `scripts/install-mesa.sh` from a fixed Ubuntu snapshot, `apt-get install --snapshot $(cat scripts/mesa-snapshot.txt) mesa-vulkan-drivers libllvm*` (snapshot.ubuntu.com; a dated ID like `20261201T000000Z`), because `noble-updates` lists only the newest Mesa, so a plain version pin breaks as soon as Mesa is updated. Bumping the snapshot is an owner PR that regenerates the goldens (0011).
4. `scripts/fetch-toolchain.sh --with-source` with `RATTLE_SRC=$HOME/rattle-src`, then write `common --override_module=rattle=$HOME/rattle-src/rattle` to `user.bazelrc`.

`.bazelrc` gains a `ci` config: `common:ci --disk_cache=~/.cache/mimesis/bazel-disk --repository_cache=~/.cache/mimesis/bazel-repo --color=no --curses=no --show_progress_rate_limit=60`, `build:ci --local_resources=memory=12000 --local_resources=cpu=4 --jobs=3` (so proof steps don't all swap at once on a 16 GiB runner), `test:ci --test_output=errors`, and a disk-cache size cap of 8 GB (`--experimental_disk_cache_gc_max_size=8G`, or its non-experimental name if Bazel 9.3.1 has one; check `bazel help build`). The repository cache keeps the Rust nightly toolchain and other fetched archives that building AnTT from source (`@antt_src`) needs, so a cold proof run doesn't download them again. The proof results alone take 7.4 GB; a smaller cap evicts them and the gate proves them again. The whole cache is about 9 GB on disk but only 2 GB compressed, which is what counts towards GitHub's 10 GB per repository. `scripts/gate.sh` passes `--config=$MIMESIS_BAZEL_CONFIG` when that variable is set.

The `gate` job (one PR with the skeleton fix, see A-RATTLE-BUILD):
- `timeout-minutes: 150`; env `MIMESIS_REQUIRE_RATTLE=1`, `MIMESIS_BAZEL_CONFIG=ci`.
- `actions/cache/restore` (pinned by commit sha) of `~/.cache/mimesis` with restore prefix `mimesis-${{ hashFiles('RATTLE_REV','toolchain/pins.tsv','MODULE.bazel','MODULE.bazel.lock','.bazelversion') }}-` (the most recent save under that prefix wins).
- The gate never saves a cache. `.github/workflows/cache-warm.yml` saves it: on `schedule` (`cron: '41 2 * * *'`) and on `workflow_dispatch`, on `main` only, it runs `bazel test //... --config=ci` and saves under the key `mimesis-<that hash>-<content key>`, where the content key is `hashFiles('**/*.rt','**/*.antt','**/BUILD.bazel')`; if a cache with that exact key exists the save step is skipped. So at most one multi-GB entry is uploaded per day and only when sources changed, instead of one per push. PRs, including fork PRs, read main's cache and never write one, so a PR can't plant a proof result that later PRs trust.
- No `secrets.*` in the gate job; `permissions: contents: read` stays.

`cold-proof.yml` runs nightly (`cron: '17 3 * * *'`) and on dispatch: same steps with no cache restore and `--disk_cache=` empty, so any stale or poisoned cache entry that hid a failing proof shows up within a day (prior-art §3.2: stale AnTT caches have accepted false statements).

### Evaluating CS21B043/setup-rattle

Read, not used. It is a 0-star third-party action whose tag can move; its `cache-proofs: true` default keeps Bazel results between runs, which we only allow from our own main branch; and it would hide the pin from `toolchain/pins.tsv`. What we take, reimplemented in `scripts/ci-setup.sh`: refuse non-x86 runners, check the binary hash after every cache hit (not just after download), and size swap to the free disk. Prior-art §3.2 recommends exactly this.

### A-RATTLE-BUILD: the first real build

`engine/core` and `demo/hello` were written against the docs and never compiled. This issue makes `bazel test //...` pass with proofs, locally and in CI:
- `MODULE.bazel`: add what the "UNVERIFIED" note anticipates if the build fails in `@antt_src`: Rattle's `rust.toolchain(...)` block (nightly/2026-08-15, same `sha256s`, `extra_rustc_flags`) plus `register_toolchains("@rust_toolchains//:all")`, and `bazel_dep(name = "rules_rust", version = "0.74.0")`, `bazel_dep(name = "rules_cc", version = "0.2.18")` matching `../rattle/rattle/MODULE.bazel`. Add only what the build proves necessary; remove the "NOT YET BUILT" comments.
- Fix `engine/core/src/lib.rt`, its `proofs/Lib.antt`, `demo/hello` until `bazel build //engine/core:engine_core //demo/hello` exits 0, with no new `requires`, no weakened `ensures`, no `proved = False`.
- Add `#[test]` functions in `engine/core` (`add` and `scale` on known values, `Vec2f` arithmetic on non-NaN inputs) so `bazel test //engine/core:engine_core.tests` runs real tests.
- Add `demo/hello/hello_test.sh` (an `sh_test` from `rules_shell`) that runs `//demo/hello` and checks stdout is exactly `hello from mimesis: (3, 4) + (1, 2), times 10, is (40, 60)`.
- Wire the CI changes above and set `MIMESIS_REQUIRE_RATTLE=1`; update the gate.sh comment ("the CI gate sets it").
- Add `demo/hello:hello_ffi`, the same program as a `rattle_binary` with `cc_deps = []`, which links Rattle's FFI image with Rust's std (the FFI README warns this "can add a few megabytes"). Strip the image before `rattle link`, never the joined file (the FFI README: "`strip` breaks the joined file"), and record the joined sizes of `hello` and `hello_ffi` in the PR body and in `bench/out/sizes.json`. They are the baseline for the 2 MB binary budget (0001, 0012).
- Record cold and warm CI wall times and the cold proof-check time of Rattle's library on the 4-vCPU runner in the PR body; they seed the build budget in spec 0012.

### Free-runner bootstrap spike

`.github/workflows/bootstrap.yml` (`workflow_dispatch`, input `rev`, default `RATTLE_REV`): ubuntu-24.04, 16 GiB swap, `timeout-minutes: 355`, a fresh `CARGO_HOME` and `RUSTUP_HOME` under `$RUNNER_TEMP`, no `~/.cargo/config.toml`, no `RUSTFLAGS`, `rustup toolchain install nightly-2026-08-15` plus the musl target, then `env -i HOME=… PATH=… ./bootstrap.sh` in a fresh clone. It fails unless `sha256sum build/rattle` equals the pin, and uploads the binary plus the bootstrap log as an artifact (90-day retention). CS21B043's 239-minute run on 4 cores suggests one job can fit in 6 h; the spike finds out on a real free runner. If ours doesn't, stage it: `scripts/bootstrap-stage.sh N` sources `bootstrap/steps.sh` and runs the body of stage N exactly as `bootstrap.sh` does (stages 0–5, `ANTT_CACHE_DIR=build/stage1/antt-cache`), with `build/` passed between jobs as an artifact. The result is an ADR in `docs/decisions/` (owner PR): reproduced or not, wall time per stage, runner CPU.

### Our release: `toolchain-<rev12>`

`.github/workflows/toolchain-release.yml` (`workflow_dispatch`, `permissions: contents: write, id-token: write, attestations: write`): take the binary from a successful bootstrap run's artifact (input `run_id`) or, before the spike succeeds, from `fetch-toolchain.sh --source abreto`; refuse unless it hashes to the pin; pack `rattle-<rev12>-x86_64-linux.tar.zst` with `rattle`, `notices/` and `BUILD-INFO.txt` (revision, binary sha256, source, the independent bootstraps it matches: anthropics/rattle#13 and the two public CI logs from prior-art §3.1); write `SHA256SUMS`; `actions/attest-build-provenance` on the binary and archive; `gh release create toolchain-<rev12> --prerelease`. A follow-up owner PR fills our row's `archive_sha256` in `toolchain/pins.tsv`. Release notes must say whether the binary came from our own bootstrap.

### Mac development path

The gate, benchmarks and releases stay x86-64 Linux. On a Mac (docs/BUILDING-RATTLE.md, "On a Mac"):
1. **Recommended: OrbStack** x86-64 Linux machine (`orb create --arch amd64 ubuntu:24.04 mimesis`) running under Rosetta, 16 GiB+ RAM assigned. The prebuilt binary runs as-is if Rosetta exposes AVX2; `scripts/doctor.sh` checks it. Rendering works headless only (lavapipe, spec 0008).
2. **UTM**: a Linux VM using Apple Virtualization with Rosetta for Linux enabled behaves like OrbStack; full x86 emulation (QEMU TCG) works but is too slow for proofs.
3. **Native ports, inner loop only**: punnerud/rattle-macos (Apache-2.0, native arm64, its own prover) for fast `.dev` proof iteration. Never for the gate, benchmarks or shipped binaries: the arm64 lowering is only tested, FFI may not work, and it is 147 commits past 3237c14. **jiayaoqijia/rattle-arm links a GPL-3.0 runtime into every binary it builds**: compatible with our AGPL but binding, so never ship or publish anything built with it.

### Bumping `RATTLE_REV`

`scripts/bump-rattle.sh --rev FULL_SHA --sha BINARY_SHA256` (owner use; the files it edits are protected):
1. Checks `--rev` exists upstream and `--sha` came from a bootstrap that printed "Stages 4 and 5 are equal" (the operator passes `--log bootstrap.log`; the script greps the line and the hash).
2. Writes `RATTLE_REV`, appends a `mimesis` row to `toolchain/pins.tsv` (archive sha `-`), runs `scripts/sync-rattle-skills.sh` against `$RATTLE_SRC` checked out at the new rev.
3. Prints the checklist: run `toolchain-release.yml`, open the PR, add an ADR, run `cold-proof.yml` on the PR branch.

## Verification

- Scripts: `shellcheck scripts/*.sh scripts/tests/*.sh` (already in the gate) and `scripts/tests/*-test.sh`, which run without network and are invoked from `scripts/gate.sh`.
- Toolchain integrity: every install path checks the extracted binary against f33002fb; no path accepts a proof cache from outside our own main branch.
- The proved build: `bazel test //...` with `MIMESIS_REQUIRE_RATTLE=1` is the required `gate` check. Nothing in this spec adds `--unproved`, `proved = False` or `axioms`.
- Cold proof nightly guards the disk cache.

## Non-goals

- Building Rattle in every CI run, or forking Rattle. We stay on upstream 3237c14 (prior-art §3.3).
- Native macOS or Windows builds of mimesis, and macOS numbers in benchmarks.
- Package managers (snekpm, maraca, …) and third-party proof packs.
- Paid or self-hosted runners for the gate (the x86 bench runner is spec 0012).

## Open questions

- Does `rattle/tests/outside`'s pattern build fully from our module, or does it need Rattle's Rust toolchain block? Answered by A-RATTLE-BUILD.
- Cold CI time on 4 vCPU with swap: Rattle documents about 5 minutes on 12 cores for the library's proofs, so expect 20 minutes or more here before mimesis's own crates. If a cold gate exceeds 150 min, split `bazel test` per package across jobs. Measured in A-RATTLE-BUILD.
- Does Rosetta in an OrbStack amd64 machine expose AVX2 on Vidhu's macOS version? Answered by A-8.

## Issues

| Key | Title | Size | Depends on |
|---|---|---|---|
| A-1 | Add `toolchain/pins.tsv` and `scripts/fetch-toolchain.sh` with hash-verified install | S | none |
| A-2 | Add `scripts/doctor.sh` with human and JSON output | S | A-1 |
| A-3 | Add `scripts/ci-setup.sh`, `ci-packages.txt`, snapshot-pinned Mesa and the `ci` Bazel config (resource limits, `/mnt` output base, 8 GB cache cap) | S | A-1 |
| A-RATTLE-BUILD | First real proved build: fix `engine/core` and `demo/hello`, wire the toolchain into CI, require Rattle | M | A-1, A-3 |
| A-4 | Nightly cold-proof workflow without cache | S | A-RATTLE-BUILD |
| A-5 | `toolchain-release.yml` and the first `toolchain-3237c1496bb7` release | S | A-1 |
| A-6 | Spike: reproduce f33002fb with a bootstrap on a free runner | L | A-1 |
| A-7 | `scripts/bump-rattle.sh` and the bump procedure | S | A-1 |
| A-8 | Verify and document the Mac path (OrbStack/UTM, native ports, GPL caveat) | S | A-2 |
| A-9 | Owner chores: branch protection, lander secret, protected pins | S | A-1 |
| A-37 | `cache-warm.yml`: scheduled, content-keyed cache saves on `main`; the gate only restores | S | A-RATTLE-BUILD |
