// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// DRAW_LINES: the line's colour.
#version 450
#extension GL_GOOGLE_include_directive : require

layout(location = 0) in vec4 v_color;

layout(location = 0) out vec4 out_color;

void main() {
  out_color = v_color;
}
