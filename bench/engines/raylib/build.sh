#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Builds the raylib port of the racer slice into out/racer (specs/0012-benchmarks.md, "Engines and ports"). It
# fetches the source tarball of the raylib version on VERSION's first line once into cache/, refuses it unless its
# sha256 is the one below, builds raylib as a static library at -O2 and links racer.c against it. Offline after the
# first fetch.
#   build.sh            build what is missing; racer.c is always recompiled
#   build.sh --clean    remove out/, so the next build.sh is a cold build (the cached tarball stays)
# Needs cc, make and curl; on Linux also the headers GLFW builds against (Debian and Ubuntu: libx11-dev libxrandr-dev
# libxinerama-dev libxcursor-dev libxi-dev libgl-dev).
set -euo pipefail
cd "$(dirname "$0")"

if [[ "${1:-}" == --clean ]]; then
  rm -rf out
  exit 0
fi

version=$(head -n 1 VERSION)
sha256=2b3ee1e2120c7a0796b33062c7e9a694dd8a8caa56a96319ac8c8ecf54a90d0b # raylib 6.0's GitHub source tarball
tarball=cache/raylib-$version.tar.gz
src=out/raylib-$version/src

sha256_of() {
  if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

if [[ ! -f $tarball ]]; then
  mkdir -p cache
  curl -fsSL -o "$tarball.part" "https://github.com/raysan5/raylib/archive/refs/tags/$version.tar.gz"
  mv "$tarball.part" "$tarball"
fi
got=$(sha256_of "$tarball")
if [[ $got != "$sha256" ]]; then
  echo "build.sh: $tarball has sha256 $got, want $sha256" >&2
  exit 1
fi

if [[ ! -f $src/libraylib.a ]]; then
  rm -rf "out/raylib-$version"
  mkdir -p out
  tar -xzf "$tarball" -C out "raylib-$version/src"
  make -C "$src" PLATFORM=PLATFORM_DESKTOP RAYLIB_BUILD_MODE=RELEASE CUSTOM_CFLAGS=-O2 -j"$(getconf _NPROCESSORS_ONLN)"
fi

if [[ $(uname -s) == Darwin ]]; then
  libs=(-framework OpenGL -framework Cocoa -framework IOKit -framework CoreAudio -framework CoreVideo)
else
  libs=(-lGL -lm -lpthread -ldl -lrt -lX11)
fi
"${CC:-cc}" -std=c99 -O2 -Wall -Wextra -o out/racer racer.c -I"$src" "$src/libraylib.a" "${libs[@]}"
echo "build.sh: out/racer (raylib $version)"
