# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# The BUILD file of @sdl3: the SDL3 prefix that scripts/fetch-sdl3.sh links at third_party/sdl3/prefix, either its own
# build (lib) or a system SDL3 (lib, lib64 or Debian's multiarch lib directory).

load("@rules_cc//cc:defs.bzl", "cc_library")

cc_library(
    name = "sdl3",
    srcs = glob(
        ["lib/libSDL3.so.0", "lib64/libSDL3.so.0", "lib/x86_64-linux-gnu/libSDL3.so.0"],
        allow_empty = True,
    ) or fail("no libSDL3.so.0 under third_party/sdl3/prefix: run scripts/fetch-sdl3.sh"),
    hdrs = glob(["include/SDL3/*.h"]),
    includes = ["include"],
    visibility = ["//visibility:public"],
)
