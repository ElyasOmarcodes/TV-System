#include <flutter/runtime_effect.glsl>

// Silk in the four colours of the accent: dark where the words stand (at the
// right edge), light where nothing is written.
precision mediump float;

uniform vec2 uSize;
uniform float uTime;
uniform vec4 uA;
uniform vec4 uB;
uniform vec4 uC;
uniform vec4 uD;

out vec4 fragColor;

void main() {
  vec2 p = FlutterFragCoord().xy / uSize;
  float wide = clamp(uSize.x / uSize.y, 0.6, 2.4);
  vec2 q = vec2(p.x * wide, p.y);
  float t = uTime * 0.16;
  for (int i = 1; i < 4; i++) {
    float f = float(i);
    q.x += 0.34 / f * sin(f * 1.9 * q.y + t * 1.7 + f * 1.3);
    q.y += 0.30 / f * cos(f * 1.7 * q.x - t * 1.2 + f * 0.7);
  }
  float s = 0.5 + 0.5 * sin(q.x * 1.7 + q.y * 1.5 + t);
  float v = clamp((1.0 - p.x) * 0.72 + s * 0.42 - 0.10 + p.y * 0.06, 0.0, 1.0);
  vec3 c = mix(uA.rgb, uB.rgb, smoothstep(0.02, 0.42, v));
  c = mix(c, uC.rgb, smoothstep(0.38, 0.74, v));
  c = mix(c, uD.rgb, smoothstep(0.74, 1.0, v));
  // Folds that catch the light.
  float fold = 0.5 + 0.5 * sin((q.x * 1.3 - q.y) * 4.2 + s * 3.0);
  c += vec3(1.0) * pow(fold, 7.0) * 0.13 * smoothstep(0.1, 0.8, v);
  c -= vec3(0.05) * pow(1.0 - fold, 5.0);
  fragColor = vec4(clamp(c, 0.0, 1.0), 1.0);
}
