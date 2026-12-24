# Getting a Rattle toolchain

mimesis builds against the Rattle commit pinned in [`RATTLE_REV`](../RATTLE_REV) (`3237c14`). Rattle has no official binary releases, and bootstrapping it from source takes hours and 32 GiB of RAM. You don't need to: the `rattle` executable is statically linked (musl), the bootstrap is reproducible, and about ten independent bootstraps of 3237c14 produce a binary with the same sha256 (see [prior-art.md §3](prior-art.md#3-toolchain-distribution)):

```
f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0  rattle
```

A prebuilt binary with exactly that hash is byte-identical to what you would build yourself. We pin it in [`toolchain/pins.tsv`](../toolchain/pins.tsv) and **always check the extracted binary**, never just the archive. Design and rationale: [specs/0003-toolchain-ci.md](../specs/0003-toolchain-ci.md).

## Option A: the hash-verified prebuilt (everyone)

Needs x86-64 Linux with AVX2, 16 GiB RAM (or 12 GiB plus swap), about 10 GB of disk, curl, git, g++, python3, zstd, SDL3's build dependencies (all in [`scripts/ci-packages.txt`](../scripts/ci-packages.txt)), and [Bazelisk](https://github.com/bazelbuild/bazelisk) installed as `bazel`.

```sh
# Rattle sources at the pinned commit next to this repo (../rattle), plus the compiler at
# ../rattle/rattle/build/rattle, hash-checked against toolchain/pins.tsv
scripts/fetch-toolchain.sh --with-source

# What is missing, with fixes (add --json for agents)
scripts/doctor.sh

# SDL3 for //platform: the system's if it is 3.4.0 or newer, else SDL 3.4.22 built once into ~/.cache/mimesis
scripts/fetch-sdl3.sh

bazel test //...
```

The first `bazel build` checks Rattle's logic and standard library: about 5 minutes on 12 cores, longer on fewer. After that, builds are incremental.

`fetch-toolchain.sh` tries, in order: our own `toolchain-3237c1496bb7` release, then [Abreto/rattle-prebuilt](https://github.com/Abreto/rattle-prebuilt) (compiler only), then the public GitHub Actions bootstrap behind [CS21B043/setup-rattle](https://github.com/CS21B043/setup-rattle). It extracts only the binary and its licence notices, so no one else's proof caches come with it. It refuses any binary whose hash differs.

If your checkout is somewhere else, set `RATTLE_SRC` for the scripts and put `common --override_module=rattle=/abs/path/to/checkout/rattle` in a git-ignored `user.bazelrc`.

**Never** use prebuilts that bundle proof results or Bazel/AnTT caches (rattleup, martinshane, rattle-tools `full`), dvelkow's build (modified flags, hash can't be checked) or ngmisl's (licence excludes us). Prechecked proofs can make false claims pass.

## On a Mac

The gate, benchmarks and releases are x86-64 Linux only. On a Mac you work in an x86-64 Linux container or VM that runs under Rosetta. Docker Desktop is verified: on macOS 27.3 (Apple M5 Pro, Docker Desktop 4.103.0), AVX2 works under Rosetta, the pinned compiler runs, and `bazel test //...` and `scripts/gate.sh` pass with all proofs. The other options are still untested. There is nothing to render yet; [specs/0008-platform.md](../specs/0008-platform.md) plans headless screenshots with lavapipe. Never publish benchmark numbers from a Mac.

1. **Docker Desktop (verified).** In its settings, turn on "Use Rosetta for x86_64/amd64 emulation on Apple Silicon" and set the memory limit to at least 16 GB. Then, in your mimesis clone on the Mac:

   ```sh
   docker run -d --init --name mimesis --platform linux/amd64 --cpus 8 --memory 14g \
     -v "$PWD:/work/mimesis" -w /work/mimesis ubuntu:24.04 sleep infinity
   docker exec -it mimesis bash
   ```

   In the container:

   ```sh
   apt-get update && grep -v '^#' scripts/ci-packages.txt | DEBIAN_FRONTEND=noninteractive xargs apt-get install -y
   curl -fsSL -o /usr/local/bin/bazel \
     https://github.com/bazelbuild/bazelisk/releases/download/v1.31.0/bazelisk-linux-amd64
   chmod +x /usr/local/bin/bazel
   scripts/fetch-toolchain.sh --with-source
   scripts/doctor.sh
   scripts/fetch-sdl3.sh
   bazel test //...
   ```

   With these limits, and Docker's own memory limit at 24 GB, the first `bazel test //...` took 6 min 43 s, downloads included (an earlier first build took 11 min), and the next one 4 s. The first run reached the container's memory limit without failing. `scripts/doctor.sh` warns that you are emulated. Its memory line shows all of Docker's memory, not the container's 14 GB, so with Docker's limit at 16 GB it warns about memory too. No build has been timed at that limit. The toolchain and Bazel's cache are in the container: `docker stop mimesis` and `docker start mimesis` keep them, `docker rm` deletes them.
2. **OrbStack (untested).** `orb create --arch amd64 ubuntu:24.04 mimesis`, give it 16 GiB+, then follow option A inside it. It also runs under Rosetta, but nobody has checked yet that AVX2 works there; `scripts/doctor.sh` tells you.
3. **UTM (untested).** Its [Rosetta option](https://docs.getutm.app/advanced/rosetta/) is for arm64 Linux VMs on Apple Virtualization, so you would also need an x86-64 container inside the VM. Full x86 emulation (QEMU) works but is too slow for proofs.
4. **Native arm64 ports, for the inner loop only.** [punnerud/rattle-macos](https://github.com/punnerud/rattle-macos) (Apache-2.0) runs `.dev` proof iteration natively. It is 147 commits past 3237c14 and its arm64 code generation is only tested, so it is never used for the gate, benchmarks or anything shipped. [jiayaoqijia/rattle-arm](https://github.com/jiayaoqijia/rattle-arm) **links a GPL-3.0 runtime into every binary it builds**: compatible with our AGPL but binding, so never ship or publish binaries built with it.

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

1. Bootstrap the new revision and keep the log that ends with "Stages 4 and 5 are equal" and the compiler's hash: option B, or `gh workflow run bootstrap.yml -f rev=<full sha>`. That run fails, because the revision has no pin yet, but its artifact has the log.
2. Check the new revision out in `../rattle` (or `RATTLE_SRC`). `scripts/bump-rattle.sh --rev <full sha> --sha <binary sha256> --log bootstrap.log` then updates `RATTLE_REV` and `toolchain/pins.tsv` and re-syncs the skills.
3. Push a branch with these changes and run `bootstrap.yml` on it. With the pin there, it passes and uploads the compiler. Then run `toolchain-release.yml` on the branch with that run's ID as `run_id` (without one it repacks the `abreto` prebuilt, which only 3237c14 has).
4. Open the PR, fix whatever broke, and run `cold-proof.yml` on the branch.
5. Record the bump as an ADR in `docs/decisions/`.

## Iterating fast

`bazel run //pkg:name.dev` rechecks only what changed and is the inner proof loop. `rattle build --unproved` skips proofs entirely and makes **no guarantees** (even safe code can corrupt memory): sketch with it locally, never land it. The gate always builds with proofs.
