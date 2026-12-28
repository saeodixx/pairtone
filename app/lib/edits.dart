import 'dart:math' as math;
import 'dart:collection';
import 'dart:ui';

import 'touch.dart';

class Adjust {
  const Adjust(this.key, this.name, this.icon, [this.min = -100]);
  final String key, name, icon; // icon은 24x24 선 그림
  final double min;
}

/// 서버의 server/schema.js와 항목이 같아야 한다. (test/engine_test.dart가 확인)
const adjusts = [
  Adjust('exposure', '노출', 'M8 12a4 4 0 1 0 8 0a4 4 0 1 0-8 0M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6L7 7M17 17l1.4 1.4M18.4 5.6L17 7M7 17l-1.4 1.4'),
  Adjust('contrast', '대비', 'M4 12a8 8 0 1 0 16 0a8 8 0 1 0-16 0M12 4v16M12 8l5-1M12 12h8M12 16l5 1'),
  Adjust('highlights', '밝은 곳', 'M4 17h16M7 17a5 5 0 0 1 10 0M12 5v3M5 9l2 2M19 9l-2 2'),
  Adjust('shadows', '어두운 곳', 'M19 14.5A8 8 0 1 1 9.5 5a6.5 6.5 0 0 0 9.5 9.5z'),
  Adjust('temp', '색온도', 'M10 14V6a2 2 0 0 1 4 0v8a4 4 0 1 1-4 0zM12 10v7'),
  Adjust('tint', '색조', 'M4 9a5 5 0 1 0 10 0a5 5 0 1 0-10 0M10 15a5 5 0 1 0 10 0a5 5 0 1 0-10 0'),
  Adjust('vibrance', '생동감', 'M12 4l2 6 6 2-6 2-2 6-2-6-6-2 6-2z'),
  Adjust('saturation', '채도', 'M12 4c4 4.5 6 7.3 6 10a6 6 0 0 1-12 0c0-2.7 2-5.5 6-10z'),
  Adjust('sharpen', '선명도', 'M12 4l8 15H4zM12 10v5', 0),
  Adjust('fade', '필름 바램', 'M4 6h16v12H4zM8 6v12M16 6v12M4 10h4M4 14h4M16 10h4M16 14h4', 0),
  Adjust('vignette', '비네팅', 'M4 5h16v14H4zM7 12a5 4.5 0 1 0 10 0a5 4.5 0 1 0-10 0'),
];

const skins = [
  Adjust('smooth', '피부결', 'M4 8c3-3 5 3 8 0s5 3 8 0M4 13c3-3 5 3 8 0s5 3 8 0M4 18c3-3 5 3 8 0s5 3 8 0', 0),
  Adjust('spot', '잡티', 'M4 12a8 8 0 1 0 16 0a8 8 0 1 0-16 0M9 10h.01M14.5 9h.01M12 14h.01M15.5 14.5h.01', 0),
  Adjust('tone', '피부톤', 'M12 4c4 4.5 6 7.3 6 10a6 6 0 0 1-12 0c0-2.7 2-5.5 6-10z', 0),
  Adjust('dark', '다크서클', 'M3 10s3.5-5 9-5 9 5 9 5-3.5 4-9 4-9-4-9-4M6 17.5c3.5 2.5 8.5 2.5 12 0', 0),
  Adjust('red', '붉은기', 'M4 12a8 8 0 1 0 16 0a8 8 0 1 0-16 0M7.5 14l1.5-2M14.5 14l1.5-2', 0),
  Adjust('oil', '번들거림', 'M12 4l2 6 6 2-6 2-2 6-2-6-6-2 6-2z', 0),
  Adjust('fold', '팔자주름', 'M9 5c0 3-3 5-3 7 0 1 1 2 2 2M15 5c0 3 3 5 3 7 0 1-1 2-2 2M9 13c-2 1-4 4-4 7M15 13c2 1 4 4 4 7', 0),
];

const faces = <String, List<Adjust>>{
  '얼굴형': [
    Adjust('small', '얼굴 크기', 'M7 12a5 6 0 1 0 10 0a5 6 0 1 0-10 0M3 7V4h3M21 7V4h-3M3 17v3h3M21 17v3h-3'),
    Adjust('slim', '갸름하게', 'M7 4c-1 7 0 16 5 16s6-9 5-16M3 11h2M19 11h2'),
    Adjust('jaw', '턱선', 'M5 7c0 7 3 12 7 12s7-5 7-12'),
    Adjust('cheek', '광대', 'M6 5c-2 5 1 8 1 14M18 5c2 5-1 8-1 14'),
    Adjust('temple', '관자놀이', 'M7 4c-3 3-3 7-1 9M17 4c3 3 3 7 1 9M8 20h8M11 8H8M13 8h3'),
    Adjust('forehead', '이마', 'M4 16c0-7 3-11 8-11s8 4 8 11M12 9v5'),
    Adjust('chin', '턱 길이', 'M6 5c0 9 2 13 6 13s6-4 6-13M12 21v.01'),
  ],
  '눈': [
    Adjust('eye', '눈 크기', 'M3 12s3.5-6 9-6 9 6 9 6-3.5 6-9 6-9-6-9-6M9.5 12a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0'),
    Adjust('etall', '눈 높이', 'M3 12s3.5-5 9-5 9 5 9 5-3.5 5-9 5-9-5-9-5M12 5V2M12 22v-3'),
    Adjust('ewide', '눈 길이', 'M5 12s2.5-4 7-4 7 4 7 4-2.5 4-7 4-7-4-7-4M3 9l-2 3 2 3M21 9l2 3-2 3'),
    Adjust('gap', '눈 사이', 'M3 12s2-3 4-3 4 3 4 3-2 3-4 3-4-3-4-3M13 12s2-3 4-3 4 3 4 3-2 3-4 3-4-3-4-3'),
    Adjust('inner', '앞트임', 'M21 9c-6-3-12-1-17 5 6 2 12 1 17-1M4 14l-2 3'),
    Adjust('tail', '눈꼬리', 'M3 14c4-6 11-7 18-6M17 5l4 3-3 4'),
    Adjust('iris', '눈동자', 'M5 12a7 7 0 1 0 14 0a7 7 0 1 0-14 0M10 12a2 2 0 1 0 4 0a2 2 0 1 0-4 0'),
    Adjust('aegyo', '애교살', 'M3 10s3.5-5 9-5 9 5 9 5M4 12c4 3 12 3 16 0M6 16.5c3.5 2 8.5 2 12 0', 0),
    Adjust('clear', '눈 맑게', 'M3 13s3.5-6 9-6 9 6 9 6-3.5 6-9 6-9-6-9-6M12 10v6M9 13h6', 0),
  ],
  '눈썹': [
    Adjust('bup', '눈썹 높이', 'M4 17c4-5 11-6 17-3M12 9V3M9 6l3-3 3 3'),
    Adjust('bgap', '눈썹 사이', 'M2 14c2-3 5-4 7-3M22 14c-2-3-5-4-7-3M12 7v10'),
    Adjust('btail', '눈썹 각도', 'M3 17c5-3 9-7 17-9M20 13V8h-5'),
  ],
  '코': [
    Adjust('nose', '콧볼', 'M9 5c0 5-4 8-4 11 0 2 2 3 4 2 2 2 4 2 6 0 2 1 4 0 4-2 0-3-4-6-4-11'),
    Adjust('bridge', '콧대', 'M10 4v13M14 4v13M8 20h8'),
    Adjust('tip', '코끝', 'M8 13a4 4 0 1 0 8 0a4 4 0 1 0-8 0M12 3v4M5 16l-2 1M19 16l2 1'),
    Adjust('nlen', '코 길이', 'M12 4v16M9 7l3-3 3 3M9 17l3 3 3-3'),
  ],
  '입': [
    Adjust('mouth', '입 크기', 'M3 12c3-1 6-4 9-2 3-2 6 1 9 2-3 4-6 5-9 5s-6-1-9-5'),
    Adjust('philtrum', '인중 길이', 'M10 3v7M14 3v7M4 16c3-1 5-3 8-2 3-1 5 1 8 2-3 3-5 4-8 4s-5-1-8-4'),
    Adjust('smile', '입꼬리', 'M4 9c2 9 14 9 16 0'),
    Adjust('full', '입술 두께', 'M4 12h16M12 8V3M12 16v5M9.5 5.5L12 3l2.5 2.5M9.5 18.5L12 21l2.5-2.5'),
    Adjust('teeth', '치아 미백', 'M7 4c-3 0-4 3-3 6s2 10 4 10 2-6 4-6 2 6 4 6 3-7 4-10-1-6-4-6-3 1-5 1-2-1-4-1z', 0),
  ],
  '메이크업': [
    Adjust('lip', '립', 'M9 11V6l6-3v8M7 11h10v9H7z', 0),
    Adjust('blush', '블러셔', 'M4 12a8 8 0 1 0 16 0a8 8 0 1 0-16 0M8 13h3M13 13h3', 0),
    Adjust('brow', '눈썹 진하게', 'M3 14c4-6 11-7 18-3-6-1-12 0-18 3', 0),
    Adjust('lid', '섀도', 'M3 15c4-9 14-9 18 0M6 14c3-4 9-4 12 0M3 15c5 3 13 3 18 0', 0),
    Adjust('liner', '아이라인', 'M3 14c4-6 12-7 18-3l2-3M5 15c4 2 10 2 14-1', 0),
    Adjust('contour', '윤곽', 'M7 4c-1 7 0 16 5 16s6-9 5-16M9 12c0 3 1 5 3 5s3-2 3-5', 0),
    Adjust('glow', '하이라이트', 'M12 3v18M12 8l1.5 2.5L16 12l-2.500 1.500L12 16l-1.500-2.500L8 12l2.500-1.500z', 0),
  ],
};

final everything = [...adjusts, ...skins, for (final g in faces.values) ...g];

final _faceKeys = {
  for (final a in skins) a.key,
  for (final g in faces.values)
    for (final a in g) a.key,
};

/// 얼굴 보정(피부, 얼굴, 터치)인지. 친구와 같이 있을 때는 이것만 만질 수 있다.
bool isFace(String key) => _faceKeys.contains(key) || isTouch(key);

/// 친구에게 보내는 이모지. server/schema.js의 REACTS와 같아야 한다.
const reacts = ['😱', '🤮', '🤣', '🤨', '😭', '🫠'];

/// AI 보정이 각 효과를 얼마나 쓰는지. light, color, hair, detail은 AI에서만 쓴다.
const ais = <String, (String name, String icon, String about, Map<String, double> fx)>{
  'all': (
    '한 번에',
    'M12 4l2 6 6 2-6 2-2 6-2-6-6-2 6-2z',
    '얼굴을 찾아 피부와 빛, 색을 한 번에 맞춰요',
    {'smooth': .5, 'spot': .9, 'tone': .25, 'dark': .6, 'red': .2, 'oil': .3, 'hair': .8, 'light': .3, 'color': .6, 'detail': .2},
  ),
  'skin': (
    '피부',
    'M4 8c3-3 5 3 8 0s5 3 8 0M4 13c3-3 5 3 8 0s5 3 8 0M4 18c3-3 5 3 8 0s5 3 8 0',
    '결은 남기고 잡티와 얼룩만 정리해요',
    {'smooth': .75, 'spot': 1, 'dark': .5, 'red': .4, 'oil': .4},
  ),
  'light': (
    '조명',
    'M8 12a4 4 0 1 0 8 0a4 4 0 1 0-8 0M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6L7 7M17 17l1.4 1.4M18.4 5.6L17 7M7 17l-1.4 1.4',
    '얼굴 쪽에 부드러운 빛을 비춰요',
    {'light': 1, 'tone': .2},
  ),
  'color': ('색감', 'M4 12a8 8 0 1 0 16 0a8 8 0 1 0-16 0M12 4v16', '사진을 살펴보고 밝기와 색을 맞춰요', {'color': 1}),
  'hair': ('잔머리', 'M7 4c-3 6 2 9 0 16M12 4c-3 6 2 9 0 16M17 4c-3 6 2 9 0 16', '얼굴에 내려온 가는 머리카락을 옅게 해요', {'hair': 1}),
  'sharp': ('선명하게', 'M12 4l8 15H4zM12 10v5', '흐린 눈매와 머릿결을 또렷하게 살려요', {'detail': 1}),
};

const filters = <String, (String, Map<String, int>)>{
  'none': ('원본', {}),
  'clear': ('맑음', {'exposure': 14, 'contrast': 8, 'shadows': 18, 'vibrance': 22, 'temp': -6}),
  'peach': ('복숭아', {'exposure': 10, 'temp': 16, 'tint': 14, 'contrast': -8, 'fade': 16, 'vibrance': 10}),
  'film': ('필름', {'contrast': 14, 'fade': 34, 'temp': 10, 'saturation': -14, 'highlights': -16, 'vignette': -18}),
  'dusk': ('노을', {'temp': 34, 'tint': 10, 'contrast': 10, 'highlights': -20, 'vibrance': 20}),
  'sea': ('바다', {'temp': -30, 'tint': -8, 'contrast': 10, 'vibrance': 18, 'shadows': 10}),
  'matte': ('차분', {'saturation': -34, 'contrast': -6, 'fade': 26, 'shadows': 12}),
  'vivid': ('쨍함', {'contrast': 26, 'vibrance': 36, 'saturation': 8, 'sharpen': 20}),
  'mono': ('흑백', {'saturation': -100, 'contrast': 22, 'sharpen': 12}),
};

const fullCrop = Rect.fromLTWH(0, 0, 1, 1);

/// 회전, 뒤집기, 수평, 자르기. crop은 90도 회전까지 끝난 화면 기준 0..1.
class Geo {
  const Geo({this.rot = 0, this.fh = false, this.fv = false, this.angle = 0, this.crop = fullCrop});
  final int rot;
  final bool fh, fv;
  final double angle;
  final Rect crop;

  factory Geo.fromJson(Map j) {
    final c = j['crop'] as Map;
    double d(Object? v) => (v as num).toDouble();
    return Geo(
      rot: (j['rot'] as num).toInt(),
      fh: j['fh'] as bool,
      fv: j['fv'] as bool,
      angle: d(j['angle']),
      crop: Rect.fromLTWH(d(c['x']), d(c['y']), d(c['w']), d(c['h'])),
    );
  }
  Map<String, Object> toJson() => {
    'rot': rot,
    'fh': fh,
    'fv': fv,
    'angle': angle,
    'crop': {'x': crop.left, 'y': crop.top, 'w': crop.width, 'h': crop.height},
  };
  Geo copyWith({int? rot, bool? fh, bool? fv, double? angle, Rect? crop}) =>
      Geo(rot: rot ?? this.rot, fh: fh ?? this.fh, fv: fv ?? this.fv, angle: angle ?? this.angle, crop: crop ?? this.crop);

  /// 보이는 그대로 시계 방향 90도
  Geo turned() => copyWith(rot: (rot + (fh != fv ? 3 : 1)) % 4, crop: Rect.fromLTWH(1 - crop.top - crop.height, crop.left, crop.height, crop.width));
  Geo flipped() => copyWith(fh: !fh, angle: -angle, crop: Rect.fromLTWH(1 - crop.left - crop.width, crop.top, crop.width, crop.height));

  Size frame(Size src) => rot.isOdd ? src.flipped : src;

  /// 기울여도 빈 모서리가 생기지 않는 확대 비율
  double zoom(Size src) {
    final f = frame(src), a = angle.abs() * math.pi / 180;
    return math.cos(a) + math.sin(a) * math.max(f.width / f.height, f.height / f.width);
  }

  /// 잘라낼 영역(px). 기울이지 않았으면 정수 픽셀에 맞춰 원본 픽셀을 그대로 옮긴다.
  Rect cropPx(Size src) {
    final f = frame(src);
    final r = Rect.fromLTWH(crop.left * f.width, crop.top * f.height, crop.width * f.width, crop.height * f.height);
    if (angle != 0) return r;
    return Rect.fromLTRB(
      r.left.roundToDouble(),
      r.top.roundToDouble(),
      math.max(r.left.round() + 1, r.right.round()).toDouble(),
      math.max(r.top.round() + 1, r.bottom.round()).toDouble(),
    );
  }

  /// 원본 위의 점(0..1)이 자르기 전 화면의 어디(0..1)에 오는지
  Offset place(Offset p, Size src) {
    final f = frame(src), z = zoom(src), a = angle * math.pi / 180;
    var x = (p.dx - .5) * src.width, y = (p.dy - .5) * src.height;
    for (var i = 0; i < rot; i++) {
      (x, y) = (-y, x);
    }
    x *= z * (fh ? -1 : 1);
    y *= z * (fv ? -1 : 1);
    return Offset((x * math.cos(a) - y * math.sin(a)) / f.width + .5, (x * math.sin(a) + y * math.cos(a)) / f.height + .5);
  }

  /// [place]의 반대. 자르기 전 화면 위의 점이 원본의 어디인지
  Offset find(Offset p, Size src) {
    final f = frame(src), z = zoom(src), a = -angle * math.pi / 180;
    final x = (p.dx - .5) * f.width, y = (p.dy - .5) * f.height;
    var u = (x * math.cos(a) - y * math.sin(a)) / z * (fh ? -1 : 1), v = (x * math.sin(a) + y * math.cos(a)) / z * (fv ? -1 : 1);
    for (var i = 0; i < rot; i++) {
      (u, v) = (v, -u);
    }
    return Offset(u / src.width + .5, v / src.height + .5);
  }

  /// 원본 화소를 살린 결과 크기
  Size output(Size src) {
    final r = cropPx(src), z = zoom(src);
    return Size(math.max(1, (r.width / z).round()).toDouble(), math.max(1, (r.height / z).round()).toDouble());
  }
}

class Edits {
  Edits() : values = {for (final a in everything) a.key: 0}, touches = SplayTreeMap();
  Edits._(this.values, this.filter, this.filterAmt, this.ai, this.aiAmt, this.geo, this.touches);
  final Map<String, int> values;
  String filter = 'none';
  int filterAmt = 100;
  String ai = 'none';
  int aiAmt = 80;
  Geo geo = const Geo();

  /// 터치 보정. 이름 순서대로 그린다.
  final SplayTreeMap<String, Touch> touches;

  factory Edits.fromJson(Map j) {
    final e = Edits();
    j.forEach((k, v) => e.set(k as String, v));
    return e;
  }
  Edits copy() => Edits._({...values}, filter, filterAmt, ai, aiAmt, geo, SplayTreeMap.of(touches));

  Object get(String key) => switch (key) {
    'filter' => filter,
    'filterAmt' => filterAmt,
    'ai' => ai,
    'aiAmt' => aiAmt,
    'geo' => geo.toJson(),
    _ => isTouch(key) ? touches[key]?.toJson() ?? false : values[key]!,
  };
  void set(String key, Object? v) {
    if (key == 'filter') {
      if (filters.containsKey(v)) filter = v as String;
    } else if (key == 'filterAmt') {
      filterAmt = (v as num).round();
    } else if (key == 'ai') {
      if (v == 'none' || ais.containsKey(v)) ai = v as String;
    } else if (key == 'aiAmt') {
      aiAmt = (v as num).round();
    } else if (key == 'geo') {
      geo = Geo.fromJson(v as Map);
    } else if (isTouch(key)) {
      v is Map ? touches[key] = Touch.fromJson(v) : touches.remove(key);
    } else if (values.containsKey(key)) {
      values[key] = (v as num).round();
    }
  }

  /// 필터와 슬라이더를 합친 값 (-1.5..1.5)
  double amount(String key) => ((values[key]! + (filters[filter]!.$2[key] ?? 0) * filterAmt / 100) / 100).clamp(key == 'saturation' ? -1.0 : -1.5, 1.5);

  /// 피부·메이크업·AI 효과의 세기 (0..1). 손으로 준 값과 AI 값을 겹친다.
  double fx(String key) {
    final hand = (values[key] ?? 0) / 100, auto = (ais[ai]?.$4[key] ?? 0) * aiAmt / 100;
    return 1 - (1 - hand) * (1 - auto);
  }

  static final _shape = [
    for (final g in faces.values)
      for (final a in g)
        if (a.min < 0) a.key,
  ];
  bool get warps => _shape.any((k) => values[k] != 0);
  bool get retouches =>
      touches.isNotEmpty ||
      warps ||
      (ai != 'none' && aiAmt > 0) ||
      skins.any((a) => values[a.key] != 0) ||
      faces.values.any((g) => g.any((a) => values[a.key] != 0));

  /// 사진 화소를 다시 그려야 하는지 가르는 값
  String get retouchKey => [
    for (final a in skins) values[a.key],
    for (final g in faces.values)
      for (final a in g) values[a.key],
    ai,
    aiAmt,
    for (final t in touches.entries) '${t.key}${t.value.length}',
  ].join(',');
}
