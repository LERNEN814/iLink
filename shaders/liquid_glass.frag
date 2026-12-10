#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

// Strict ImageFilter.shader uniform contract: uSize (0..1), custom floats (2..9),
// and uTexture automatically bound by Flutter's BackdropFilter/ImageFiltered.
uniform vec2 uSize;
uniform float uRadius;
uniform float uRefraction;
uniform float uDispersion;
uniform float uTintR;
uniform float uTintG;
uniform float uTintB;
uniform float uTintA;
uniform float uDark;
uniform sampler2D uTexture;

out vec4 fragColor;

float sdRoundBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec2 roundBoxNormal(vec2 p, vec2 b, float r) {
  const float eps = 1.0;
  float dx = sdRoundBox(p + vec2(eps, 0.0), b, r) - sdRoundBox(p - vec2(eps, 0.0), b, r);
  float dy = sdRoundBox(p + vec2(0.0, eps), b, r) - sdRoundBox(p - vec2(0.0, eps), b, r);
  vec2 g = vec2(dx, dy);
  float len = length(g);
  return len > 1e-4 ? g / len : vec2(0.0);
}

vec2 toSamplerUv(vec2 uv) {
  vec2 clamped = clamp(uv, vec2(0.002), vec2(0.998));
  #ifdef IMPELLER_TARGET_OPENGLES
  clamped.y = 1.0 - clamped.y;
  #endif
  return clamped;
}

void main() {
  vec2 size = max(uSize, vec2(1.0));
  vec2 frag = FlutterFragCoord().xy;
  vec2 halfSize = size * 0.5;
  vec2 p = frag - halfSize;
  float radius = clamp(uRadius, 1.0, min(halfSize.x, halfSize.y));

  float dist = sdRoundBox(p, halfSize, radius);
  float bevel = max(14.0, min(28.0, radius * 0.9));
  float rimBand = smoothstep(-bevel, 0.0, dist);
  vec2 normal = roundBoxNormal(p, halfSize, radius);

  // Optical lens bending along the curved glass rim.
  vec2 baseUv = frag / size;
  vec2 refractOffset = -normal * (uRefraction * rimBand * rimBand) / size;
  vec2 refractedUv = baseUv + refractOffset;

  // Subtle chromatic dispersion (RGB channel separation) near the curved edge.
  vec2 dispStep = normal * (uDispersion * rimBand) / size;
  float rChan = texture(uTexture, toSamplerUv(refractedUv + dispStep)).r;
  float gChan = texture(uTexture, toSamplerUv(refractedUv)).g;
  float bChan = texture(uTexture, toSamplerUv(refractedUv - dispStep)).b;
  float alpha = texture(uTexture, toSamplerUv(refractedUv)).a;
  vec3 color = vec3(rChan, gChan, bChan);

  // Vibrancy boost so refracted backdrop remains crisp under the tint.
  float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
  color = mix(vec3(luma), color, 1.18);

  // Tint composite.
  vec3 tint = vec3(uTintR, uTintG, uTintB);
  color = mix(color, tint, clamp(uTintA, 0.0, 1.0));

  // Directional top-left specular rim highlight + subtle inner edge catch-light.
  float edgeLine = smoothstep(-2.0, -0.2, dist) * (1.0 - smoothstep(0.0, 0.8, dist));
  float keyLight = max(0.0, dot(normal, normalize(vec2(-0.65, -0.76))));
  float bounceLight = max(0.0, dot(normal, normalize(vec2(0.6, 0.8)))) * 0.35;
  float specularStrength = uDark > 0.5 ? 0.42 : 0.65;
  color += vec3(1.0) * edgeLine * (0.14 + 0.86 * (keyLight + bounceLight)) * specularStrength;

  // Soft interior highlight gradient near the top edge.
  float topGlow = smoothstep(0.35, 0.0, baseUv.y) * (uDark > 0.5 ? 0.04 : 0.08);
  color += vec3(topGlow);

  fragColor = vec4(clamp(color, 0.0, 1.0), max(alpha, 1.0));
}
