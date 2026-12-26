# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later

# The BUILD file of @sdl3: the SDL3 prefix that scripts/fetch-sdl3.sh links at third_party/sdl3/prefix, either its own
# build (lib) or a system SDL3 (lib, lib64 or Debian's multiarch lib directory). libSDL3.so.0 is the name programs
# load; libSDL3.so is there for a Rattle binary's link, which rules_rust does with `-lSDL3`.

load("@rules_cc//cc:defs.bzl", "cc_library")

DIRS = ["lib", "lib64", "lib/x86_64-linux-gnu"]

cc_library(
    name = "sdl3",
    srcs = glob(
        [d + "/libSDL3.so.0" for d in DIRS] + [d + "/libSDL3.so" for d in DIRS],
        allow_empty = True,
    ) or fail("no libSDL3.so.0 under third_party/sdl3/prefix: run scripts/fetch-sdl3.sh"),
    hdrs = glob(["include/SDL3/*.h"]),
    includes = ["include"],
    visibility = ["//visibility:public"],
)
