// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The `coverage` function of design/motion/group-split/split.js, on the GPU.
// Shapes are on a 100 x 100 canvas.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform float uSize; // side of the painted square, in logical pixels
uniform float uPixel; // one device pixel, in canvas units
uniform vec4 uColor;
uniform vec3 uDiscs[6]; // x, y, radius
uniform vec4 uStrands[6]; // start x, start y, delta x, delta y
uniform vec2 uJoins[6]; // half width, fillet

out vec4 fragColor;

void main() {
  vec2 point = FlutterFragCoord().xy * 100.0 / uSize;
  float cell = 1000.0;
  for (int i = 0; i < 6; i++) {
    cell = min(cell, length(point - uDiscs[i].xy) - uDiscs[i].z);
  }
  float shape = cell;
  for (int i = 0; i < 6; i++) {
    vec2 start = uStrands[i].xy;
    vec2 delta = uStrands[i].zw;
    float t = clamp(
      dot(point - start, delta) / max(dot(delta, delta), 0.0001), 0.0, 1.0);
    float d = length(point - start - t * delta) - uJoins[i].x;
    float k = uJoins[i].y;
    float h = k > 0.0 ? max(k - abs(cell - d), 0.0) : 0.0;
    float joined = min(cell, d) - (h > 0.0 ? h * h / (4.0 * k) : 0.0);
    shape = min(shape, joined);
  }
  float alpha = uColor.a * clamp(0.5 - shape / uPixel, 0.0, 1.0);
  fragColor = vec4(uColor.rgb * alpha, alpha);
}
