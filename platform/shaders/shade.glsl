// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Spec 0007's shading rules for one pixel of a mesh, per pixel: lit.frag and unlit.frag are this with and without
// lighting. Where this and 0007 disagree, this is wrong.
#include "frame.glsl"
#include "mesh.glsl"
#include "bayer.glsl"

layout(set = 2, binding = 0) uniform sampler2D u_texture; // the material's texture; the executor binds white for 0

layout(location = 0) in vec3 v_world;
layout(location = 1) in vec3 v_normal;
layout(location = 2) in vec2 v_uv;
layout(location = 3) in vec4 v_color;

layout(location = 0) out vec4 out_color;

const uint MATERIAL_CUTOUT = 2u;
const uint MATERIAL_VERTEX_COLOR = 8u;
const uint DRAW_SCREEN_DOOR = 1u;

// GLSL's smoothstep(e0, e1, x), which is undefined when e0 >= e1; there it is a hard edge at e0 (a spot whose inner
// and outer cones are the same).
float edge(float e0, float e1, float x) {
  if (e1 <= e0) {
    return step(e0, x);
  }
  float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

// color × smoothstep(cos_outer, cos_inner, dot(−L, dir)) × max(0, n·L) × clamp(1 − d/range, 0, 1)²
vec3 spot(Spot s, vec3 n) {
  vec3 to_light = s.pos - v_world;
  float d = length(to_light);
  vec3 l = d > 0.0 ? to_light / d : vec3(0.0);
  float falloff = s.range > 0.0 ? clamp(1.0 - d / s.range, 0.0, 1.0) : 0.0;
  return s.color * edge(s.cos_outer, s.cos_inner, dot(-l, s.dir)) * max(0.0, dot(n, l)) * falloff * falloff;
}

vec4 shade(bool lit) {
  // base × texel × (vertex colour if flag) × tint
  vec4 c = rgba(draw.base_color) * texture(u_texture, v_uv) * rgba(draw.tint);
  if ((draw.material_flags & MATERIAL_VERTEX_COLOR) != 0u) {
    c *= v_color;
  }
  if ((draw.material_flags & MATERIAL_CUTOUT) != 0u && c.a < 0.5) {
    discard;
  }
  if ((draw.draw_flags & DRAW_SCREEN_DOOR) != 0u && bayer4(ivec2(gl_FragCoord.xy)) > 0.5) {
    discard;
  }
  vec3 rgb = c.rgb;
  if (lit) {
    // A back face is only drawn for a double-sided material; it is lit from its own side.
    vec3 n = normalize(gl_FrontFacing ? v_normal : -v_normal);
    vec3 light = frame.ambient + frame.sun_color * max(0.0, dot(n, frame.sun_dir));
    for (uint i = 0u; i < min(frame.spot_count, 4u); i++) {
      light += spot(frame.spots[i], n);
    }
    rgb *= light;
  }
  vec4 e = rgba(draw.emissive);
  rgb += e.rgb * e.a;
  if (frame.fog_on != 0u) {
    // Linear by eye distance; with fog_end <= fog_start, a wall at fog_start.
    float d = distance(frame.camera_pos, v_world);
    float span = frame.fog_end - frame.fog_start;
    float f = span > 0.0 ? clamp((d - frame.fog_start) / span, 0.0, 1.0) : step(frame.fog_start, d);
    rgb = mix(rgb, frame.fog_color, f);
  }
  return vec4(rgb, c.a);
}
