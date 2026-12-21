# Getting a Rattle toolchain

mimesis builds against the Rattle commit pinned in [`RATTLE_REV`](../RATTLE_REV) (`3237c14`). Rattle has no official binary releases, and bootstrapping it from source takes hours and 32 GiB of RAM. You don't need to: the `rattle` executable is statically linked (musl), the bootstrap is reproducible, and about ten independent bootstraps of 3237c14 produce a binary with the same sha256 (see [prior-art.md §3](prior-art.md#3-toolchain-distribution)):

```
f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0  rattle
```

A prebuilt binary with exactly that hash is byte-identical to what you would build yourself. We pin it in [`toolchain/pins.tsv`](../toolchain/pins.tsv) and **always check the extracted binary**, never just the archive. Design and rationale: [specs/0003-toolchain-ci.md](../specs/0003-toolchain-ci.md).

## Option A: the hash-verified prebuilt (everyone)

Needs x86-64 Linux with AVX2, 16 GiB RAM (or 12 GiB plus swap), about 10 GB of disk, gcc, and [Bazelisk](https://github.com/bazelbuild/bazelisk) installed as `bazel`.

```sh
# Rattle sources at the pinned commit next to this repo (../rattle), plus the compiler at
# ../rattle/rattle/build/rattle, hash-checked against toolchain/pins.tsv
scripts/fetch-toolchain.sh --with-source

# What is missing, with fixes (add --json for agents)
scripts/doctor.sh

bazel test //...
```

The first `bazel build` checks Rattle's logic and standard library: about 5 minutes on 12 cores, longer on fewer. After that, builds are incremental.

`fetch-toolchain.sh` tries, in order: our own `toolchain-3237c1496bb7` release, then [Abreto/rattle-prebuilt](https://github.com/Abreto/rattle-prebuilt) (compiler only), then the public GitHub Actions bootstrap behind [CS21B043/setup-rattle](https://github.com/CS21B043/setup-rattle). It extracts only the binary and its licence notices, so no one else's proof caches come with it. It refuses any binary whose hash differs.

**Until `scripts/fetch-toolchain.sh` lands** (backlog issue A-1), do the same by hand:

```sh
git clone https://github.com/anthropics/rattle ../rattle
git -C ../rattle checkout "$(cat RATTLE_REV)"
tmp=$(mktemp -d)
curl -fsSL -o "$tmp/r.tar.zst" \
  https://github.com/Abreto/rattle-prebuilt/releases/download/build-3237c1496/rattle-3237c1496-x86_64-linux.tar.zst
echo "fcec0b030477421eee3fcfed62a8ffec79705e6d007699c8fb0bc8937a4d7d55  $tmp/r.tar.zst" | sha256sum -c
tar --zstd -xf "$tmp/r.tar.zst" -C "$tmp" rattle notices/
echo "f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0  $tmp/rattle" | sha256sum -c
install -m 0755 "$tmp/rattle" ../rattle/rattle/build/rattle
cp -r "$tmp/notices" ../rattle/rattle/build/rattle-notices
```

If your checkout is somewhere else, set `RATTLE_SRC` for the scripts and put `common --override_module=rattle=/abs/path/to/checkout/rattle` in a git-ignored `user.bazelrc`.

**Never** use prebuilts that bundle proof results or Bazel/AnTT caches (rattleup, martinshane, rattle-tools `full`), dvelkow's build (modified flags, hash can't be checked) or ngmisl's (licence excludes us). Prechecked proofs can make false claims pass.

## On a Mac

The gate, benchmarks and releases are x86-64 Linux only. On a Mac you work inside an x86-64 Linux VM:

1. **OrbStack (recommended).** `orb create --arch amd64 ubuntu:24.04 mimesis`, give it 16 GiB+, then follow option A inside it. It runs under Rosetta, which must expose AVX2 for the compiler to run; `scripts/doctor.sh` checks this and warns that you are emulated. Rendering works headless only (lavapipe screenshots, [specs/0008-platform.md](../specs/0008-platform.md)). Expect builds to be slower than native Linux, and never publish benchmark numbers from it.
2. **UTM.** A Linux VM on Apple Virtualization with "Use Rosetta" enabled behaves like OrbStack. Full x86 emulation (QEMU) works but is too slow for proofs.
3. **Native arm64 ports, for the inner loop only.** [punnerud/rattle-macos](https://github.com/punnerud/rattle-macos) (Apache-2.0) runs `.dev` proof iteration natively. It is 147 commits past 3237c14 and its arm64 code generation is only tested, so it is never used for the gate, benchmarks or anything shipped. [jiayaoqijia/rattle-arm](https://github.com/jiayaoqijia/rattle-arm) **links a GPL-3.0 runtime into every binary it builds**: compatible with our AGPL but binding, so never ship or publish binaries built with it.

> Status: the Mac path is written from research, not yet verified on hardware (backlog issue A-8).

## Option B: bootstrap it yourself (toolchain maintainer)

Needed only to reproduce the reference hash or bump the revision. x86-64 Linux with AVX2, 32 GiB RAM (CS21B043's published build info reports 239 minutes on a 4-core, 15 GiB machine), about 10 GB of disk, rustup, gcc, Bash 4.4+, GNU coreutils 8.31+, network access. Use a clean environment: no `~/.cargo/config.toml`, no `RUSTFLAGS`, no `target-cpu=native`.

```sh
git clone https://github.com/anthropics/rattle && cd rattle
git checkout "$(cat /path/to/mimesis/RATTLE_REV)"
cd rattle
(cd ../antt && rustup target add x86_64-unknown-linux-musl)
tmux new -s rattle './bootstrap.sh 2>&1 | tee bootstrap.log'   # silent for an hour at a time is normal
sha256sum build/rattle                                         # must equal the pin
```

Don't pass a compiler to `bootstrap.sh` (`./bootstrap.sh build/rattle` trusts it). If the hash differs from the pin, don't use or publish the binary; report it on the toolchain epic. Our own releases (`toolchain-<rev12>`) are published by the `toolchain-release.yml` workflow with a provenance attestation, not by hand.

## Bumping the pinned revision

Owner PRs only (`RATTLE_REV` and `toolchain/pins.tsv` are protected):

1. Bootstrap the new revision (option B, or the `bootstrap.yml` workflow) and keep the log that ends with "Stages 4 and 5 are equal".
2. `scripts/bump-rattle.sh --rev <full sha> --sha <binary sha256> --log bootstrap.log` updates `RATTLE_REV` and `toolchain/pins.tsv` and re-syncs the skills.
3. Run `toolchain-release.yml`, open the PR, fix whatever broke, and run `cold-proof.yml` on the branch.
4. Record the bump as an ADR in `docs/decisions/`.

## Iterating fast

`bazel run //pkg:name.dev` rechecks only what changed and is the inner proof loop. `rattle build --unproved` skips proofs entirely and makes **no guarantees** (even safe code can corrupt memory): sketch with it locally, never land it. The gate always builds with proofs.
