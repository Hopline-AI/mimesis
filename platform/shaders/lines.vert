// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// DRAW_LINES: the record's items are the instance buffer as they are (7 words: a, b, color), drawn as a line list of
// 2 vertices per instance; vertex 0 is a, vertex 1 is b.
#version 450
#extension GL_GOOGLE_include_directive : require
#define UNIFORM_SET 1
#include "frame.glsl"
#include "space.glsl"

layout(location = 0) in vec3 a_a;
layout(location = 1) in vec3 a_b;
layout(location = 2) in vec4 a_color; // unorm8 × 4

layout(location = 0) out vec4 v_color;

void main() {
  vec3 p = gl_VertexIndex == 0 ? a_a : a_b;
  v_color = a_color;
  gl_Position = draw.space == SPACE_SCREEN ? screen_to_clip(p.xy) : frame.view_proj * vec4(p, 1.0);
}
