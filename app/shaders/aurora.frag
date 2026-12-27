#include <flutter/runtime_effect.glsl>

uniform vec2 uResolution;
uniform float uTime;
uniform float uBeat;
uniform float uReduceMotion;
uniform vec4 uBaseTop;
uniform vec4 uBaseBottom;
uniform vec4 uColorTeal;
uniform vec4 uColorGreen;
uniform vec4 uColorViolet;
uniform vec4 uColorMagenta;
uniform vec4 uArtTint;

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float noise2D(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
  float v = 0.0;
  v += 0.62 * noise2D(p);
  p = p * 2.07 + vec2(11.3, 7.1);
  v += 0.38 * noise2D(p);
  return v;
}

void main() {
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 uv = fragCoord / max(uResolution, vec2(1.0));
  vec2 p = vec2(uv.x * 1.45, uv.y);

  // Night sky base gradient (#060A14 -> #0B1224)
  vec3 col = mix(uBaseTop.rgb, uBaseBottom.rgb, clamp(uv.y * 1.08, 0.0, 1.0));

  float t = uReduceMotion > 0.5 ? 1.25 : uTime;
  float beatBoost = (uReduceMotion > 0.5) ? 0.0 : clamp(uBeat, 0.0, 1.0) * 0.28;

  // Flowing northern lights ribbon 1 (primary teal-to-emerald curtain)
  float wave1 = sin(p.x * 3.1 + t * 0.38) * 0.09 + (fbm2(vec2(p.x * 2.1 + t * 0.08, t * 0.11)) - 0.5) * 0.24;
  float band1Y = 0.26 + wave1;
  float d1 = abs(uv.y - band1Y);
  float curtain1 = exp(-d1 * 7.2) * smoothstep(0.0, 0.16, uv.y + 0.05) * smoothstep(0.95, 0.12, uv.y);
  float ray1 = 0.65 + 0.35 * fbm2(vec2(p.x * 6.5 - t * 0.16, uv.y * 1.8));
  vec3 aurora1 = mix(uColorTeal.rgb, uColorGreen.rgb, smoothstep(0.15, 0.85, uv.x + wave1));
  col += aurora1 * curtain1 * ray1 * (0.42 + beatBoost);

  // Flowing ribbon 2 (violet-to-magenta upper harmonic veil)
  float wave2 = cos(p.x * 2.4 - t * 0.29) * 0.10 + (fbm2(vec2(p.x * 2.8 - t * 0.06, t * 0.09 + 3.7)) - 0.5) * 0.22;
  float band2Y = 0.38 + wave2;
  float d2 = abs(uv.y - band2Y);
  float curtain2 = exp(-d2 * 5.8) * smoothstep(0.05, 0.30, uv.y) * smoothstep(0.92, 0.22, uv.y);
  float ray2 = 0.60 + 0.40 * fbm2(vec2(p.x * 5.2 + t * 0.12, uv.y * 2.1 + 5.1));
  vec3 aurora2 = mix(uColorViolet.rgb, uColorMagenta.rgb, smoothstep(0.32, 0.92, uv.x + 0.12 * sin(t * 0.25)));
  col += aurora2 * curtain2 * ray2 * (0.31 + beatBoost * 0.85);

  // Soft reflection haze picked up subtly from active album art color
  float artMix = clamp(uArtTint.a, 0.0, 0.45);
  float artMask = exp(-abs(uv.y - 0.33) * 4.5) * 0.55;
  col += uArtTint.rgb * artMask * artMix * (1.0 + beatBoost);

  // Gentle vignette keeping bottom and edges deep midnight for text legibility
  float vig = smoothstep(1.15, 0.28, length((uv - vec2(0.5, 0.35)) * vec2(1.1, 1.3)));
  col = mix(uBaseTop.rgb, col, mix(0.68, 1.0, vig));

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
