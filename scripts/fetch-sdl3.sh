#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Makes SDL3 available to Bazel as @sdl3 by linking third_party/sdl3/prefix (specs/0008-platform.md):
#   scripts/fetch-sdl3.sh
# A system SDL3 of at least 3.4.0 (per pkg-config) is used as it is. Otherwise the SDL 3.4.22 tarball is downloaded,
# checked against its pinned sha256 and built with CMake and Ninja into ~/.cache/mimesis/sdl3-3.4.22, which is inside
# the CI cache. Once that build is complete, a rerun changes nothing. The build needs the packages in
# scripts/ci-packages.txt.
set -euo pipefail
cd "$(dirname "$0")/.."

version=3.4.22
sha256=60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427
url="https://github.com/libsdl-org/SDL/releases/download/release-$version/SDL3-$version.tar.gz"
link=third_party/sdl3/prefix

die() { echo "fetch-sdl3: $*" >&2; exit 1; }

if command -v pkg-config >/dev/null && pkg-config --atleast-version=3.4.0 sdl3; then
  prefix="$(pkg-config --variable=prefix sdl3)"
  echo "fetch-sdl3: using the system's SDL $(pkg-config --modversion sdl3) in $prefix"
else
  prefix="$HOME/.cache/mimesis/sdl3-$version"
  # Written last, so a build that was cut short is redone.
  if [[ "$(cat "$prefix/.sha256" 2>/dev/null)" == "$sha256" ]]; then
    echo "fetch-sdl3: SDL $version is already built in $prefix"
  else
    for tool in curl sha256sum cmake ninja; do
      command -v "$tool" >/dev/null || die "$tool is not installed (see scripts/ci-packages.txt)"
    done
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL --retry 3 -o "$tmp/sdl3.tar.gz" "$url"
    got="$(sha256sum < "$tmp/sdl3.tar.gz" | cut -d' ' -f1)"
    [[ "$got" == "$sha256" ]] || die "$url has sha256 $got, but $sha256 is pinned: not building it"
    tar -xzf "$tmp/sdl3.tar.gz" -C "$tmp"
    rm -rf "$prefix"
    # SDL uses X11's XTest extension only to warp the mouse, which mimesis doesn't, so no libxtst-dev is needed.
    cmake -S "$tmp/SDL3-$version" -B "$tmp/build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_INSTALL_LIBDIR=lib -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TESTS=OFF \
      -DSDL_X11_XTEST=OFF
    cmake --build "$tmp/build"
    cmake --install "$tmp/build"
    echo "$sha256" > "$prefix/.sha256"
    echo "fetch-sdl3: built SDL $version in $prefix"
  fi
fi

# Only when it changes, so that Bazel has no reason to fetch @sdl3 again.
if [[ "$(readlink "$link" 2>/dev/null)" != "$prefix" ]]; then
  mkdir -p "${link%/*}"
  ln -sfn "$prefix" "$link"
fi
echo "fetch-sdl3: $link -> $prefix"
