#version 460 core
// 피부, 얼굴 모양, 메이크업, AI. 원본 좌표에서 그리므로 회전·자르기와 상관없이 같은 자리에 걸린다.
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;    // 원본(또는 줄인 원본)의 크기 px
uniform vec2 uOrigin;  // 두 눈 사이 px
uniform vec2 uDir;     // 얼굴의 기울기 (cos, sin)
uniform float uFace;   // 얼굴 폭 px
uniform float uCount;  // 모양 바꾸기 개수
uniform vec4 uSkin;    // 피부 평균색, 밝기
uniform vec4 uA;       // 피부결, 잡티, 피부톤, 다크서클
uniform vec4 uB;       // 붉은기, 번들거림, 잔머리, 조명
uniform vec4 uC;       // 또렷함, 립, 블러셔, 눈썹
uniform vec4 uAuto;    // 색 맞추기 배율 rgb, 세기
uniform vec2 uLevel;   // 가장 어두운 곳, 가장 밝은 곳
uniform vec4 uD;       // 팔자주름, 치아, 눈 맑게, 애교살
uniform vec4 uE;       // 섀도, 아이라인, 윤곽, 하이라이트
uniform vec4 uTouch;   // 칠한 곳이 있는지, 민 곳이 있는지, 밀기 칸 수 가로, 세로
uniform vec4 uOps[80]; // (중심 xy, 반지름 xy), (옮기기 xy, 늘리기 xy). 얼굴 폭이 1인 좌표
uniform sampler2D uTex;
uniform sampler2D uSoft;
uniform sampler2D uMask;  // r 피부로 볼 곳, g 입술, b 눈 밑
uniform sampler2D uPaint; // r 볼, g 눈썹, b 얼굴 안쪽
uniform sampler2D uMore;  // 2x2 칸. retouch.dart의 _more
uniform sampler2D uHand;  // 2x2 칸. touch.dart의 atlas
uniform sampler2D uPush;  // 칸마다 12비트 숫자 둘
out vec4 fragColor;

const vec3 W = vec3(0.2126, 0.7152, 0.0722);
float lum(vec3 c) { return dot(c, W); }
vec2 chroma(vec3 c) { return vec2(c.b - lum(c), c.r - lum(c)) * vec2(0.54, 0.635); }

/// 이 색이 피부색일 가능성
float like(vec3 c) { return (1.0 - smoothstep(0.055, 0.115, distance(chroma(c), chroma(uSkin.rgb)))) * smoothstep(0.10, 0.24, lum(c)); }

vec3 more(vec2 uv, vec2 at) { return texture(uMore, (clamp(uv, 0.002, 0.998) + at) * 0.5).rgb; }
vec3 hand(vec2 uv, vec2 at) { return texture(uHand, (clamp(uv, 0.002, 0.998) + at) * 0.5).rgb; }

vec2 node(vec2 i) {
  vec3 t = floor(texture(uPush, (min(i, uTouch.zw - 1.0) + 0.5) / uTouch.zw).rgb * 255.0 + 0.5);
  float hi = floor(t.g / 16.0);
  return (vec2(t.r * 16.0 + hi, (t.g - hi * 16.0) * 256.0 + t.b) - 2048.0) / 4095.0 * 0.4;
}

/// 손으로 민 만큼 (긴 변이 1)
vec2 pushed(vec2 uv) {
  vec2 g = clamp(uv, 0.0, 1.0) * (uTouch.zw - 1.0);
  vec2 b = floor(g);
  vec2 f = g - b;
  return mix(mix(node(b), node(b + vec2(1.0, 0.0)), f.x), mix(node(b + vec2(0.0, 1.0)), node(b + vec2(1.0, 1.0)), f.x), f.y);
}

/// 아주 가까운 평균
vec3 around(vec2 uv, vec3 c, vec2 near) {
  vec3 v = c * 0.2;
  v += 0.1 * (texture(uTex, uv + vec2(near.x, 0.0)).rgb + texture(uTex, uv - vec2(near.x, 0.0)).rgb);
  v += 0.1 * (texture(uTex, uv + vec2(0.0, near.y)).rgb + texture(uTex, uv - vec2(0.0, near.y)).rgb);
  v += 0.1 * (texture(uTex, uv + near * 0.7).rgb + texture(uTex, uv - near * 0.7).rgb);
  v += 0.1 * (texture(uTex, uv + near * vec2(0.7, -0.7)).rgb + texture(uTex, uv + near * vec2(-0.7, 0.7)).rgb);
  return v;
}

/// 누런 기를 빼고 밝힌다
vec3 whiten(vec3 c) {
  float l = lum(c);
  return pow(clamp(mix(c, vec3(l) * vec3(0.99, 1.0, 1.015), 0.72), 0.0, 1.0), vec3(0.74));
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 q = p - uOrigin;
  q = vec2(q.x * uDir.x + q.y * uDir.y, q.y * uDir.x - q.x * uDir.y) / uFace;
  if (uCount > 0.0) {
    vec2 moved = vec2(0.0);
    for (int i = 0; i < 40; i++) {
      if (float(i) >= uCount) break;
      vec4 at = uOps[i * 2];
      vec4 how = uOps[i * 2 + 1];
      vec2 v = q - at.xy;
      vec2 d = v / at.zw;
      float t = max(0.0, 1.0 - dot(d, d));
      moved += t * t * (how.xy + v * how.zw);
    }
    q -= moved;
    p -= vec2(moved.x * uDir.x - moved.y * uDir.y, moved.y * uDir.x + moved.x * uDir.y) * uFace;
  }
  if (uTouch.y > 0.0) p += pushed(p / uSize) * max(uSize.x, uSize.y);
  vec2 uv = p / uSize;
  vec4 src = texture(uTex, uv);
  vec3 c = src.rgb;

  vec2 near = max(uFace * 0.006, 1.0) / uSize;
  vec3 fine = around(uv, c, near);
  vec3 soft = texture(uSoft, uv).rgb;

  // 손으로 지운 잡티: 가까운 깨끗한 자리를 가져와 덮는다
  float heal = uTouch.x > 0.0 ? hand(uv, vec2(1.0, 1.0)).r : 0.0;
  if (heal > 0.0) {
    vec3 far = hand(uv, vec2(0.0, 1.0));
    vec2 to = uv + (far.rg - 0.5) * 0.5 * max(uSize.x, uSize.y) / uSize;
    vec3 o = texture(uTex, to).rgb;
    fine = mix(fine, around(to, o, near) * far.b * 2.0, heal);
    c = mix(c, o * far.b * 2.0, heal);
    soft = mix(soft, texture(uSoft, to).rgb * far.b * 2.0, heal);
  }
  vec3 grain = c - fine; // 모공과 솜털
  vec3 mask = texture(uMask, uv).rgb;
  vec3 paint = texture(uPaint, uv).rgb;
  float skin = mask.r * like(soft);

  // 잔머리: 피부 위의 가늘고 어두운 줄을 둘레의 밝은 피부로 덮는다
  if (uB.z > 0.0) {
    vec3 sum = vec3(0.0);
    float w = 0.0;
    float a = 0.4;
    for (int i = 0; i < 12; i++) {
      float r = uFace * (i < 6 ? 0.012 : 0.024);
      vec3 s = texture(uTex, uv + vec2(cos(a), sin(a)) * r / uSize).rgb;
      float k = pow(lum(s) + 0.01, 5.0);
      sum += s * k;
      w += k;
      a += 1.0471976;
    }
    sum /= w;
    float line = smoothstep(0.03, 0.10, lum(sum) - lum(c)) * mask.r * paint.b;
    line *= 1.0 - smoothstep(0.07, 0.14, distance(chroma(sum), chroma(uSkin.rgb)));
    c = mix(c, sum + grain * 0.3, line * uB.z * 0.9);
    fine = mix(fine, sum, line * uB.z * 0.9);
  }

  c -= ((fine - soft) * 0.72 + grain * 0.22) * uA.x * skin;
  // 잡티: 둘레가 모두 자기보다 밝은 점. 코 옆 그림자나 얼굴선은 한쪽이 어두워 걸리지 않는다
  if (uA.y > 0.0) {
    vec3 ring = vec3(0.0);
    float least = 1.0;
    float a = 0.2;
    for (int i = 0; i < 10; i++) {
      vec3 s = texture(uSoft, uv + vec2(cos(a), sin(a)) * uFace * 0.04 / uSize).rgb;
      ring += s * 0.1;
      least = min(least, lum(s));
      a += 0.62831853;
    }
    float d = mix(least, lum(ring), 0.4) - lum(fine);
    c = mix(c, ring + grain * 0.4, smoothstep(0.012, 0.05, d) * mask.r * like(ring) * uA.y);
  }

  // 팔자주름: 둘레 볼보다 어두운 만큼만 올린다
  if (uD.x > 0.0) {
    float fold = more(uv, vec2(0.0, 0.0)).r * uD.x;
    float wide = 0.0;
    float w = 0.001;
    float a = 0.3;
    for (int i = 0; i < 8; i++) {
      vec3 s = texture(uSoft, uv + vec2(cos(a), sin(a)) * uFace * 0.075 / uSize).rgb;
      float k = like(s);
      wide += lum(s) * k;
      w += k;
      a += 0.78539816;
    }
    float up = clamp(wide / w / max(lum(soft), 0.05), 1.0, 1.5);
    c = mix(c, (soft + grain * 0.7) * up, fold * 0.8 * like(soft));
  }

  // 다크서클: 눈 밑을 볼 밝기에 가깝게
  float lift = clamp(uSkin.a / max(lum(soft), 0.05), 1.0, 1.55);
  c = mix(c, mix(c * lift, uSkin.rgb * lum(c) * lift / uSkin.a, 0.3), uA.w * mask.b * 0.75);

  float l = lum(c);
  float redder = max(0.0, (c.r - c.g) - (uSkin.r - uSkin.g) * 0.82 * l / uSkin.a);
  c += vec3(-0.46, 0.08, 0.05) * redder * uB.x * skin;
  float shine = max(0.0, l - uSkin.a - 0.10);
  c *= 1.0 - uB.y * skin * 0.5 * shine / max(l, 0.01);

  // 피부톤: 고르게, 조금 밝게
  l = lum(c);
  c = mix(c, uSkin.rgb * l / uSkin.a, 0.22 * uA.z * skin);
  c = mix(c, pow(max(c, 0.0), vec3(0.78)), uA.z * skin * 0.7);

  // 치아와 눈. 입술·잇몸·눈동자는 색과 밝기로 뺀다
  if (uD.y + uD.z + uD.w > 0.0) {
    vec3 in1 = more(uv, vec2(0.0, 0.0));
    l = lum(c);
    float pale = 1.0 - smoothstep(0.34, 0.60, (c.r - min(c.g, c.b)) / max(c.r, 0.05));
    c = mix(c, whiten(c), in1.g * uD.y * pale * smoothstep(0.20, 0.38, l));
    c = mix(c, whiten(c), in1.b * uD.z * 0.62 * pale * smoothstep(0.24, 0.44, l));
    c += (c - soft) * in1.b * uD.z * 0.35;
    float puff = more(uv, vec2(1.0, 0.0)).b;
    float under = more(uv, vec2(0.0, 1.0)).b;
    c = mix(c, c * 1.16 + vec3(0.035, 0.024, 0.022), puff * uD.w * 0.9);
    c *= 1.0 - vec3(0.13, 0.17, 0.17) * under * uD.w;
  }

  // 메이크업
  if (uE.x + uE.y + uE.z + uE.w > 0.0) {
    vec3 eye = more(uv, vec2(1.0, 0.0));
    vec3 face = more(uv, vec2(0.0, 1.0));
    c = mix(c, c * vec3(0.76, 0.56, 0.52), eye.r * uE.x * 0.85);
    c = mix(c, c * vec3(0.20, 0.16, 0.16), eye.g * uE.y * 0.9);
    c = mix(c, c * vec3(0.72, 0.62, 0.58), face.r * uE.z * 0.75 * like(soft));
    c = mix(c, 1.0 - (1.0 - c) * (1.0 - vec3(0.30, 0.27, 0.24)), face.g * uE.w * 0.8 * like(soft));
  }
  l = lum(c);
  c = mix(c, vec3(0.86, 0.20, 0.26) * (l * 1.15 + 0.16) + max(0.0, l - 0.62) * 0.8, uC.y * mask.g * 0.62);
  c = mix(c, c * vec3(1.04, 0.83, 0.85) + vec3(0.02, 0.0, 0.006), uC.z * paint.r * 0.62);
  c = mix(c, c * vec3(0.50, 0.46, 0.45), uC.w * paint.g * (1.0 - smoothstep(0.35, 0.85, l / uSkin.a) * 0.55));

  // 조명: 얼굴 왼쪽 위에서 오는 부드러운 빛
  if (uB.w > 0.0) {
    vec2 g = q - vec2(-0.18, 0.12);
    float lit = exp(-dot(g, g) * 0.85);
    c = pow(clamp(c, 0.0, 1.0), vec3(exp2(-uB.w * (0.72 * lit - 0.10))));
  }
  // 손으로 칠한 곳
  if (uTouch.x > 0.0) {
    vec3 a = hand(uv, vec2(0.0, 0.0));
    vec3 b = hand(uv, vec2(1.0, 0.0));
    c -= ((fine - soft) * 0.85 + grain * 0.45) * a.r;
    c = pow(clamp(c, 0.0, 1.0), vec3(exp2(a.b * 0.62 - a.g * 0.62)));
    c = mix(c, whiten(c), b.r);
    l = lum(c);
    c *= 1.0 - b.g * 0.75 * max(0.0, l - min(uSkin.a, 0.62)) / max(l, 0.01);
    c += (c - soft) * b.b * 0.35 + grain * b.b * 1.3;
  }
  c += grain * uC.x * (1.9 - 1.3 * skin);
  c = mix(c, (c * uAuto.rgb - uLevel.x) / (uLevel.y - uLevel.x), uAuto.a);
  fragColor = vec4(clamp(c, 0.0, 1.0) * src.a, src.a);
}
