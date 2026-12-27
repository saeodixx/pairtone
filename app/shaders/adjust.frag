#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;    // 지금 그리는 영역의 크기
uniform vec2 uTexel;   // 텍스처 한 픽셀 (0..1)
uniform vec2 uOffset;  // 전체 사진에서 이 조각의 시작 (0..1)
uniform vec2 uSpan;    // 전체 사진에서 이 조각의 비율 (0..1)
uniform vec4 uLight;   // 노출, 대비, 밝은 영역, 어두운 영역
uniform vec4 uColor;   // 색온도, 색조, 생동감, 채도
uniform vec4 uFeel;    // 선명도, 바램, 비네팅, 선명도 반경(px)
uniform sampler2D uTex;
out vec4 fragColor;

const vec3 W = vec3(0.2126, 0.7152, 0.0722);
vec3 at(vec2 uv, float x, float y) { return texture(uTex, uv + vec2(x, y) * uTexel * uFeel.w).rgb; }

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 src = texture(uTex, uv);
  vec3 c = src.rgb;

  if (uFeel.x > 0.0) {
    vec3 b = at(uv, 1.0, 0.0) + at(uv, -1.0, 0.0) + at(uv, 0.0, 1.0) + at(uv, 0.0, -1.0)
           + 0.7 * (at(uv, 0.7, 0.7) + at(uv, -0.7, 0.7) + at(uv, 0.7, -0.7) + at(uv, -0.7, -0.7));
    c = clamp(c + (c - b / 6.8) * uFeel.x * 1.6, 0.0, 1.0);
  }
  if (uLight.x != 0.0 || uColor.x != 0.0 || uColor.y != 0.0) {
    vec3 gain = vec3(1.0 + 0.35 * uColor.x, 1.0 - 0.22 * uColor.y, 1.0 - 0.35 * uColor.x);
    gain /= dot(gain, W);
    c = pow(pow(c, vec3(2.2)) * gain * exp2(uLight.x * 1.8), vec3(1.0 / 2.2));
    c = clamp(c, 0.0, 1.0);
  }
  float l = dot(c, W);
  float n = l;
  float d = 1.0 - l;
  n += uLight.w * 1.7 * l * d * d * d;
  n += uLight.z * (uLight.z > 0.0 ? 1.7 * l * l * l * d : 0.22 * l * l * l);
  c = clamp(c * (n / max(l, 0.001)), 0.0, 1.0);

  c = clamp((c - 0.5) * (1.0 + uLight.y * (uLight.y > 0.0 ? 0.8 : 0.5)) + 0.5, 0.0, 1.0);

  l = dot(c, W);
  float sat = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
  c = clamp(mix(vec3(l), c, max(0.0, (1.0 + uColor.w) * (1.0 + uColor.z * (1.0 - sat)))), 0.0, 1.0);

  c = mix(c, c * 0.8 + 0.12, uFeel.y);
  vec2 p = uOffset + uv * uSpan - 0.5;
  c *= 1.0 + uFeel.z * 0.8 * smoothstep(0.3, 1.0, length(p) * 1.41421356);
  fragColor = vec4(clamp(c, 0.0, 1.0) * src.a, src.a);
}
