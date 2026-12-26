// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The retro post-process of 0007's POST record, scene_color to post_color at the internal size: if flags bit 1, the
// ordered dither c + (bayer4[x & 3][y & 3] / 16 − 0.5) × dither / 255; then, if flags bit 0, the nearest palette
// colour by squared RGB distance, ties to the lowest index. With both bits clear it copies.
#version 450
#extension GL_GOOGLE_include_directive : require
#include "bayer.glsl"

layout(set = 2, binding = 0) uniform sampler2D u_scene;   // scene_color
layout(set = 2, binding = 1) uniform sampler2D u_palette; // 256 × 1 RGBA8, filled from PALETTE_SET

// Uniform slot 0: POST's dither and flags, and PALETTE_SET's count.
layout(std140, set = 3, binding = 0) uniform Post {
  uint dither;
  uint flags;
  uint palette_count;
} post;

layout(location = 0) out vec4 out_color;

const uint POST_QUANTISE = 1u;
const uint POST_DITHER = 2u;

void main() {
  ivec2 p = ivec2(gl_FragCoord.xy);
  vec3 c = texelFetch(u_scene, p, 0).rgb;
  if ((post.flags & POST_DITHER) != 0u) {
    c += (bayer4(p) - 0.5) * float(post.dither) / 255.0;
  }
  if ((post.flags & POST_QUANTISE) != 0u) {
    vec3 nearest = c;
    float best = 0.0;
    for (uint i = 0u; i < min(post.palette_count, 256u); i++) {
      vec3 q = texelFetch(u_palette, ivec2(int(i), 0), 0).rgb;
      float e = dot(c - q, c - q);
      // Only a strictly nearer colour replaces the one found, so a tie keeps the lower index.
      if (i == 0u || e < best) {
        best = e;
        nearest = q;
      }
    }
    c = nearest;
  }
  out_color = vec4(c, 1.0);
}
