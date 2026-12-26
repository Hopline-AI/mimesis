// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// DRAW_QUADS: texel × colour. The scene pass never blends, so a world billboard drops its pixels with alpha below 0.5,
// like a cutout material; screen quads keep them for the overlay pass's alpha blend.
#version 450
#extension GL_GOOGLE_include_directive : require
#define UNIFORM_SET 3
#include "space.glsl"

layout(set = 2, binding = 0) uniform sampler2D u_texture; // the record's texture; the executor binds white for 0

layout(location = 0) in vec2 v_texel;
layout(location = 1) in vec4 v_color;

layout(location = 0) out vec4 out_color;

void main() {
  vec4 c = texture(u_texture, v_texel / vec2(textureSize(u_texture, 0))) * v_color;
  if (draw.space == SPACE_WORLD && c.a < 0.5) {
    discard;
  }
  out_color = c;
}
