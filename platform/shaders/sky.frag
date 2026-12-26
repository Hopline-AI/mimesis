// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// DRAW_SKY: a gradient over the view ray's elevation, from inv_view_proj. The ray's y (the sine of its elevation)
// goes from the horizon colour at 0 through mid at 0.5 to zenith at 1; below the horizon is the horizon colour.
#version 450
#extension GL_GOOGLE_include_directive : require
#define UNIFORM_SET 3
#include "frame.glsl"

// The draw block (uniform slot 1): DRAW_SKY's three colours.
layout(std140, set = 3, binding = 1) uniform Sky {
  uint zenith;
  uint mid;
  uint horizon;
} sky;

layout(location = 0) in vec2 v_ndc;

layout(location = 0) out vec4 out_color;

void main() {
  vec4 near = frame.inv_view_proj * vec4(v_ndc, 0.0, 1.0);
  vec4 far = frame.inv_view_proj * vec4(v_ndc, 1.0, 1.0);
  float y = clamp(normalize(far.xyz / far.w - near.xyz / near.w).y, 0.0, 1.0);
  vec3 c = y < 0.5 ? mix(rgba(sky.horizon).rgb, rgba(sky.mid).rgb, y * 2.0)
                   : mix(rgba(sky.mid).rgb, rgba(sky.zenith).rgb, y * 2.0 - 1.0);
  out_color = vec4(c, 1.0);
}
