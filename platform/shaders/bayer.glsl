// Copyright 2026 Hopline Private Limited
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The 4×4 Bayer matrix of 0007's screen-door discard and POST dither: bayer4[x & 3][y & 3] / 16 for pixel (x, y),
// which counts from the top-left corner like gl_FragCoord under SDL_GPU.
float bayer4(ivec2 p) {
  const float m[16] = float[16](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
  return m[(p.x & 3) * 4 + (p.y & 3)] / 16.0;
}
