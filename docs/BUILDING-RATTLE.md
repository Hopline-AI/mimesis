# Getting a Rattle toolchain

mimesis builds against a Rattle checkout pinned in [`RATTLE_REV`](../RATTLE_REV). Rattle has no binary releases, and bootstrapping it from source takes **4–6 hours on 12 cores with 32 GiB of RAM**. Only one person needs to do that: the `rattle` executable is statically linked (musl), so we build it once per pinned revision and share it.

## Option A: use the shared toolchain (most contributors)

```sh
# 1. Rattle sources at the pinned commit, next to this repo
git clone https://github.com/anthropics/rattle ../rattle
git -C ../rattle checkout "$(cat RATTLE_REV)"

# 2. The prebuilt compiler from our toolchain release
scripts/fetch-toolchain.sh          # downloads to ../rattle/rattle/build/rattle and checks its sha256

# 3. Bazelisk installed as `bazel`, gcc, x86-64 Linux with AVX2, 16 GiB RAM
scripts/doctor.sh
```

The first `bazel build` checks Rattle's logic and standard library, about 5 minutes on 12 cores. After that, builds are incremental.

> `scripts/fetch-toolchain.sh` and the `toolchain-<rev>` release are tracked in the backlog (epic "Toolchain & CI"). Until they land, use option B or ask in the toolchain issue for a copy.

## Option B: bootstrap it yourself (the toolchain maintainer)

You need x86-64 Linux with AVX2, **32 GiB RAM** (16 GiB plus swap may work at lower parallelism, but it is untested), about 10 GB of disk, rustup, gcc, Bash 4.4+, GNU coreutils 8.31+, and network access. A rented VM works: 16 vCPU / 32 GiB, for example Hetzner CCX33 or AWS c7i.4xlarge, for a few hours.

```sh
git clone https://github.com/anthropics/rattle && cd rattle
git checkout "$(cat /path/to/mimesis/RATTLE_REV)"
cd rattle
(cd ../antt && rustup target add x86_64-unknown-linux-musl)
tmux new -s rattle './bootstrap.sh 2>&1 | tee bootstrap.log'   # silent for an hour at a time is normal
ls -la build/rattle
sha256sum build/rattle
```

Then publish it for everyone else (needs write access to Hopline-AI/mimesis):

```sh
rev=$(git rev-parse HEAD)
gh release create "toolchain-${rev:0:12}" build/rattle \
  --repo Hopline-AI/mimesis --prerelease \
  --title "Rattle toolchain ${rev:0:12}" \
  --notes "rattle built by bootstrap.sh at anthropics/rattle@${rev}. sha256: $(sha256sum build/rattle | cut -d' ' -f1)"
```

## Bumping the pinned revision

1. Bootstrap the new revision (option B) and publish its release.
2. Open a PR that changes `RATTLE_REV`, runs `scripts/sync-rattle-skills.sh`, and fixes whatever broke.
3. Note the bump in `docs/decisions/`.

## Iterating fast

`rattle build --unproved` skips proofs, which makes it the fastest loop, but it makes **no guarantees**: even safe code can corrupt memory. Use it while you sketch. The gate always builds with proofs.
