#include <flutter/runtime_effect.glsl>

// A drop that breathes, and swells with the voice.
precision mediump float;

uniform vec2 uSize;
uniform float uTime;
uniform float uLevel;
uniform vec4 uA;
uniform vec4 uB;
uniform vec4 uC;

out vec4 fragColor;

float edge(float a, float t, float wild) {
  return sin(a * 3.0 + t * 1.1) * 0.5 + sin(a * 5.0 - t * 1.6) * 0.28 * wild + sin(a * 2.0 + t * 0.7) * 0.42;
}

void main() {
  vec2 p = (FlutterFragCoord().xy - 0.5 * uSize) / min(uSize.x, uSize.y) * 2.0;
  float d = length(p);
  float a = atan(p.y, p.x);
  float soft = 3.0 / min(uSize.x, uSize.y);
  float push = 0.018 + 0.085 * uLevel;
  vec4 c = vec4(0.0);
  // Three rings of light around it, each a little later than the last.
  for (int i = 3; i >= 1; i--) {
    float f = float(i);
    float r = 0.52 + f * (0.035 + 0.095 * uLevel) + push * edge(a, uTime - f * 0.5, 1.0) * (1.0 + f * 0.35);
    float in_ = 1.0 - smoothstep(r - soft, r + soft, d);
    float w = in_ * (0.20 - f * 0.045);
    c = mix(c, vec4(mix(uB.rgb, uC.rgb, f / 3.0), 1.0), w);
  }
  float r = 0.50 + 0.03 * uLevel + push * edge(a, uTime, 1.0);
  float in_ = 1.0 - smoothstep(r - soft, r + soft, d);
  vec2 q = p * 1.6;
  for (int i = 1; i < 4; i++) {
    float f = float(i);
    q.x += 0.45 / f * sin(f * 1.8 * q.y + uTime * 0.6 + f);
    q.y += 0.45 / f * cos(f * 1.6 * q.x - uTime * 0.5 + f);
  }
  float v = 0.5 + 0.5 * sin(q.x * 1.2 + q.y);
  vec3 body = mix(mix(uA.rgb, uB.rgb, smoothstep(0.0, 0.6, v)), uC.rgb, smoothstep(0.55, 1.0, v));
  float shine = pow(clamp(1.0 - length(p - vec2(-0.16, -0.22)) * 1.9, 0.0, 1.0), 2.0);
  body += vec3(0.30) * shine;
  body *= 0.86 + 0.14 * (1.0 - smoothstep(0.1, 0.52, d));
  c = mix(c, vec4(clamp(body, 0.0, 1.0), 1.0), in_);
  fragColor = vec4(c.rgb * 1.0, c.a);
}
