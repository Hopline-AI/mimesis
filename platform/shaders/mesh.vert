// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// 0007's 28-byte vertex to clip space, for lit.frag and unlit.frag. Lighting is per pixel, so this only carries the
// position, normal, uv and colour into world space.
#version 450
#extension GL_GOOGLE_include_directive : require
#define UNIFORM_SET 1
#include "frame.glsl"
#include "mesh.glsl"

layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec2 a_uv;
layout(location = 2) in vec4 a_normal; // snorm8 × 4, w ignored
layout(location = 3) in vec4 a_color;  // unorm8 × 4

layout(location = 0) out vec3 v_world;
layout(location = 1) out vec3 v_normal;
layout(location = 2) out vec2 v_uv;
layout(location = 3) out vec4 v_color;

void main() {
  vec4 world = draw.model * vec4(a_pos, 1.0);
  v_world = world.xyz;
  // The inverse transpose keeps normals perpendicular to the surface under non-uniform scale.
  v_normal = transpose(inverse(mat3(draw.model))) * a_normal.xyz;
  v_uv = a_uv;
  v_color = a_color;
  gl_Position = frame.view_proj * world;
}
