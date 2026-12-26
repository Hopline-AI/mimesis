// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// A mesh pixel lit by ambient, the sun and up to four spots, per pixel (0007's shading rules, in shade.glsl).
#version 450
#extension GL_GOOGLE_include_directive : require
#define UNIFORM_SET 3
#include "shade.glsl"

void main() {
  out_color = shade(true);
}
