// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// DRAW_QUADS: the record's items are the instance buffer as they are (8 words: x y z w h, u0|v0, u1|v1, color),
// drawn as 6 vertices (two triangles) per instance. In space 1, x y is the top-left corner in pixels and w h the size
// in pixels; in space 0, x y z is the centre of a billboard that faces the camera, w h wide and high in world units.
// uv0 is the top-left texel, uv1 the bottom-right.
#version 450
#extension GL_GOOGLE_include_directive : require
#define UNIFORM_SET 1
#include "frame.glsl"
#include "space.glsl"

layout(location = 0) in vec3 a_xyz;
layout(location = 1) in vec2 a_wh;
layout(location = 2) in uvec2 a_uv0; // u16 × 2, texels
layout(location = 3) in uvec2 a_uv1;
layout(location = 4) in vec4 a_color; // unorm8 × 4

layout(location = 0) out vec2 v_texel;
layout(location = 1) out vec4 v_color;

void main() {
  // Each corner as a fraction (right, down) of the quad.
  const vec2 corners[6] = vec2[6](vec2(0, 0), vec2(1, 0), vec2(0, 1), vec2(0, 1), vec2(1, 0), vec2(1, 1));
  vec2 k = corners[gl_VertexIndex];
  v_texel = mix(vec2(a_uv0), vec2(a_uv1), k);
  v_color = a_color;
  if (draw.space == SPACE_SCREEN) {
    gl_Position = screen_to_clip(a_xyz.xy + k * a_wh);
  } else {
    // The camera's right and up in world space are view_proj's first two rows, scaled: exact for the symmetric
    // perspective and orthographic projections of spec 0004.
    mat4 m = frame.view_proj;
    vec3 right = normalize(vec3(m[0][0], m[1][0], m[2][0]));
    vec3 up = normalize(vec3(m[0][1], m[1][1], m[2][1]));
    vec2 o = (k - 0.5) * a_wh;
    gl_Position = m * vec4(a_xyz + right * o.x - up * o.y, 1.0);
  }
}
