#version 460 core
// 윤곽은 남기고 피부 얼룩만 뭉갠 사진을 만든다.
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;
uniform float uRadius; // px
uniform float uRange;  // 이보다 색 차이가 크면 윤곽으로 본다
uniform sampler2D uTex;
out vec4 fragColor;

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec4 src = texture(uTex, p / uSize);
  vec3 c = src.rgb, sum = c;
  float w = 1.0, a = 0.0;
  for (int i = 1; i <= 40; i++) {
    float r = sqrt(float(i) / 40.0);
    a += 2.39996323;
    vec3 s = texture(uTex, clamp((p + vec2(cos(a), sin(a)) * r * uRadius) / uSize, vec2(0.0), vec2(1.0))).rgb;
    vec3 d = s - c;
    float k = exp(-dot(d, d) / (2.0 * uRange * uRange) - r * r);
    sum += s * k;
    w += k;
  }
  fragColor = vec4(sum / w, 1.0);
}
