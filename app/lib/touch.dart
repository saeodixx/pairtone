import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Offset, Rect, Size;

/// 터치 보정 도구. 서버의 server/schema.js와 이름이 같아야 한다.
const touchTools = <String, (String name, String about, String icon, int strength)>{
  'push': ('밀기', '바꾸고 싶은 곳을 살살 밀어요', 'M12 4v16M4 12h16M9 7l3-3 3 3M9 17l3 3 3-3M7 9l-3 3 3 3M17 9l3 3-3 3', 60),
  'heal': ('잡티 지우기', '지울 점을 콕 눌러요', 'M4 12a8 8 0 1 0 16 0a8 8 0 1 0-16 0M9.5 12h5M12 9.5v5', 100),
  'soft': ('매끈하게', '문지른 곳의 피부결을 정리해요', 'M4 8c3-3 5 3 8 0s5 3 8 0M4 13c3-3 5 3 8 0s5 3 8 0M4 18c3-3 5 3 8 0s5 3 8 0', 60),
  'light': ('밝게', '문지른 곳을 밝혀요', 'M8 12a4 4 0 1 0 8 0a4 4 0 1 0-8 0M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6L7 7M17 17l1.4 1.4M18.4 5.6L17 7M7 17l-1.4 1.4', 40),
  'shade': ('음영', '문지른 곳에 그늘을 넣어요', 'M19 14.5A8 8 0 1 1 9.5 5a6.5 6.5 0 0 0 9.5 9.5z', 40),
  'white': ('하얗게', '치아나 눈 흰자를 문질러요', 'M7 4c-3 0-4 3-3 6s2 10 4 10 2-6 4-6 2 6 4 6 3-7 4-10-1-6-4-6-3 1-5 1-2-1-4-1z', 60),
  'matte': ('보송하게', '번들거리는 곳을 문질러요', 'M12 4c4 4.5 6 7.3 6 10a6 6 0 0 1-12 0c0-2.7 2-5.5 6-10zM5 5l14 14', 60),
  'crisp': ('또렷하게', '눈매나 머릿결을 문질러요', 'M12 4l8 15H4zM12 10v5', 50),
  'erase': ('지우개', '터치 보정한 곳을 원래대로 돌려요', 'M9 19l-5-5 9-9 6 6-8 8zM8.5 9.5l6 6M9 19h11', 100),
};

/// 손가락으로 그은 한 획. 밀기와 'back'은 밀린 뒤의 자리, 나머지는 원본 위의 자리(0..1)에 둔다.
/// 'back'은 지우개가 밀기를 되돌리는 획.
class Touch {
  Touch(this.tool, this.size, this.strength, this.at, [this.from]);
  factory Touch.fromJson(Map j) => Touch(j['k'] as String, _d(j['r']), (j['s'] as num).round(), _list(j['p']), j['o'] == null ? null : _list(j['o']));
  final String tool;
  final double size; // 붓 반지름. 긴 변이 1
  final int strength;
  final List<double> at; // x, y, x, y ...
  final List<double>? from; // 잡티 지우기: 가져올 곳까지의 거리 x, y(긴 변이 1), 밝기 배율

  static const most = 64, limit = 300; // 한 획의 점, 사진 한 장의 획
  static double _d(Object? v) => (v as num).toDouble();
  static List<double> _list(Object? l) => [for (final v in l as List) _d(v)];

  Map<String, Object> toJson() => {'k': tool, 'r': size, 's': strength, 'p': at, 'o': ?from};
  bool get moves => tool == 'push' || tool == 'back';
  int get length => at.length ~/ 2;
}

/// 획의 이름. 이름 순서가 곧 그린 순서라서 어느 기기에서나 결과가 같다.
String touchKey(Iterable<String> used) {
  var t = DateTime.now().millisecondsSinceEpoch;
  if (used.isNotEmpty) t = math.max(t, int.parse(used.last.substring(2, 11), radix: 36) + 1);
  final r = math.Random();
  return 't_${t.toRadixString(36).padLeft(9, '0')}${[for (var i = 0; i < 3; i++) r.nextInt(36).toRadixString(36)].join()}';
}

bool isTouch(String key) => key.startsWith('t_');

/// 획들을 셰이더가 읽을 그림으로 바꾼다. 뒤에 이어 그리는 동안에는 늘어난 만큼만 다시 계산한다.
class TouchLayer {
  TouchLayer(this.size, this.pixels, this.pixelSize) {
    final k = 160 / size.longestSide;
    gw = math.max(8, (size.width * k).round());
    gh = math.max(8, (size.height * k).round());
    _field = Float32List(gw * gh * 2);
    final m = math.min(1.0, 900 / size.longestSide);
    cell = Size((size.width * m).ceilToDouble(), (size.height * m).ceilToDouble());
  }
  final Size size;

  /// 잡티를 덮을 깨끗한 자리를 찾을 때 보는 작은 사진
  final Uint8List pixels;
  final (int, int) pixelSize;
  late final int gw, gh;
  late final Size cell;

  /// 칸마다 얼마나 떨어진 곳을 보여 줄지 (긴 변이 1)
  late Float32List _field;
  static const reach = .2;

  /// 2x2 칸: 왼쪽 위 (매끈·밝게·음영), 오른쪽 위 (하얗게·보송·또렷), 왼쪽 아래 (가져올 거리 x, y, 밝기 배율), 오른쪽 아래 (잡티 자리)
  ui.Image? atlas, push, _under;
  bool moved = false;
  List<(String, int)> _done = const [];
  int _underCount = 0;

  void update(Map<String, Touch> touches) {
    final now = [for (final e in touches.entries) (e.key, e.value.length)];
    if (now.length == _done.length && now.indexed.every((e) => e.$2 == _done[e.$1])) return;
    final list = touches.values.toList();
    // 앞의 획이 그대로이고 마지막 획만 자랐거나 뒤에 새로 붙었으면 이어서 한다
    var same = 0;
    while (same < _done.length && same < now.length && _done[same] == now[same]) {
      same++;
    }
    final grown = same == _done.length - 1 && same < now.length && now[same].$1 == _done[same].$1 && now[same].$2 > _done[same].$2;
    final append = same == _done.length || grown;
    _bend(list, append ? same : 0, append && grown ? _done[same].$2 : 0, fresh: !append);
    _draw(list, append && _underCount <= same);
    _done = now;
  }

  // ---- 밀기 ----

  Offset _at(double x, double y) {
    x = x.clamp(0, gw - 1.0);
    y = y.clamp(0, gh - 1.0);
    final x0 = math.min(x.floor(), gw - 2), y0 = math.min(y.floor(), gh - 2);
    final fx = x - x0, fy = y - y0, i = (y0 * gw + x0) * 2, j = i + gw * 2;
    double v(int c) => (_field[i + c] * (1 - fx) + _field[i + 2 + c] * fx) * (1 - fy) + (_field[j + c] * (1 - fx) + _field[j + 2 + c] * fx) * fy;
    return Offset(v(0), v(1));
  }

  /// 화면에 보이는 점 [p](0..1)가 원본의 어느 점인지
  Offset source(Offset p) {
    if (!moved) return p;
    final d = _at(p.dx * (gw - 1), p.dy * (gh - 1)) * size.longestSide;
    return Offset(p.dx + d.dx / size.width, p.dy + d.dy / size.height);
  }

  void _bend(List<Touch> list, int start, int points, {required bool fresh}) {
    var dirty = false;
    if (fresh && moved) {
      _field = Float32List(gw * gh * 2);
      moved = false;
      dirty = true;
    }
    for (var i = start; i < list.length; i++) {
      final t = list[i], from = i == start ? points : 0;
      if (!t.moves) continue;
      if (t.tool == 'push') {
        for (var n = math.max(1, from); n < t.length; n++) {
          _pushOne(t, n);
          dirty = moved = true;
        }
      } else if (moved) {
        for (var n = from; n < t.length; n++) {
          _back(t, n);
          dirty = true;
        }
      }
    }
    if (dirty) _encode();
  }

  /// 획의 n번째 점 (긴 변이 1인 좌표)
  Offset _p(Touch t, int n) => Offset(t.at[n * 2] * size.width, t.at[n * 2 + 1] * size.height) / size.longestSide;
  Offset _unit(int x, int y) => Offset(x / (gw - 1) * size.width, y / (gh - 1) * size.height) / size.longestSide;

  void _each(Rect area, void Function(int x, int y) f) {
    final kx = (gw - 1) * size.longestSide / size.width, ky = (gh - 1) * size.longestSide / size.height;
    final x1 = math.min(gw - 1, (area.right * kx).ceil()), y1 = math.min(gh - 1, (area.bottom * ky).ceil());
    for (var y = math.max(0, (area.top * ky).floor()); y <= y1; y++) {
      for (var x = math.max(0, (area.left * kx).floor()); x <= x1; x++) {
        f(x, y);
      }
    }
  }

  void _pushOne(Touch t, int n) {
    final a = _p(t, n - 1), all = _p(t, n) - a, r = math.max(t.size, .02);
    // 한 번에 많이 옮기면 접히므로 잘게 나눈다
    final steps = math.max(1, (all.distance / (r * .2)).ceil()).clamp(1, 40), step = all / steps.toDouble();
    for (var i = 0; i < steps; i++) {
      final c = a + step * (i + .5), move = step * (t.strength / 100);
      final next = <(int, double, double)>[];
      _each(Rect.fromCircle(center: c, radius: r), (x, y) {
        final u = _unit(x, y), d = (u - c).distanceSquared / (r * r);
        if (d >= 1) return;
        final w = (1 - d) * (1 - d), s = move * w;
        final kx = (gw - 1) * size.longestSide / size.width, ky = (gh - 1) * size.longestSide / size.height;
        final v = _at(x - s.dx * kx, y - s.dy * ky) - s;
        next.add(((y * gw + x) * 2, v.dx.clamp(-reach, reach), v.dy.clamp(-reach, reach)));
      });
      for (final (at, dx, dy) in next) {
        _field[at] = dx;
        _field[at + 1] = dy;
      }
    }
  }

  void _back(Touch t, int n) {
    final c = _p(t, n), r = math.max(t.size, .02);
    _each(Rect.fromCircle(center: c, radius: r), (x, y) {
      final d = (_unit(x, y) - c).distanceSquared / (r * r);
      if (d >= 1) return;
      final keep = 1 - (1 - d) * (1 - d) * .5 * t.strength / 100, i = (y * gw + x) * 2;
      _field[i] *= keep;
      _field[i + 1] *= keep;
    });
  }

  /// 한 칸을 12비트 숫자 둘로 적는다. 2048이 움직임 없음.
  void _encode() {
    // 화소를 바로 올리는 decodeImageFromPixelsSync는 Skia 기기에서 안 되므로, 칸마다 한 색 네모로 그린다
    final rec = ui.PictureRecorder(), c = ui.Canvas(rec);
    const rows = 60; // 꼭짓점 번호가 16비트라 나눠 그린다
    for (var top = 0; top < gh; top += rows) {
      final n = math.min(rows, gh - top) * gw;
      final at = Float32List(n * 8), color = Int32List(n * 4), order = Uint16List(n * 6);
      for (var i = 0; i < n; i++) {
        int code(double v) => (v / (reach * 2) * 4095 + 2048).round().clamp(0, 4095);
        final f = (top * gw + i) * 2, x = (i % gw).toDouble(), y = (top + i ~/ gw).toDouble();
        final argb = 0xff000000 | code(_field[f]) << 12 | code(_field[f + 1]);
        at.setAll(i * 8, [x, y, x + 1, y, x + 1, y + 1, x, y + 1]);
        color.fillRange(i * 4, i * 4 + 4, argb);
        final v = i * 4;
        order.setAll(i * 6, [v, v + 1, v + 2, v, v + 2, v + 3]);
      }
      c.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, at, colors: color, indices: order), ui.BlendMode.dst, ui.Paint());
    }
    final p = rec.endRecording();
    push?.dispose();
    push = p.toImageSync(gw, gh);
    p.dispose();
  }

  // ---- 칠하기 ----

  void _draw(List<Touch> list, bool append) {
    final old = append ? _under : null, from = old == null ? 0 : _underCount;
    if (list.skip(from).every((t) => t.moves) && atlas != null && append) return;
    ui.Image record(void Function(ui.Canvas) f) {
      final rec = ui.PictureRecorder(), c = ui.Canvas(rec);
      f(c);
      final p = rec.endRecording(), out = p.toImageSync(cell.width.toInt() * 2, cell.height.toInt() * 2);
      p.dispose();
      return out;
    }

    // 마지막 획은 아직 자라는 중일 수 있어 따로 얹는다
    final last = math.max(0, list.length - 1);
    if (old == null || last > from) {
      final made = record((c) {
        old == null ? c.drawColor(const ui.Color(0xff000000), ui.BlendMode.src) : c.drawImage(old, Offset.zero, ui.Paint());
        for (final t in list.sublist(from, last)) {
          _stroke(c, t);
        }
      });
      _under?.dispose();
      _under = made;
      _underCount = last;
    }
    final made = record((c) {
      c.drawImage(_under!, Offset.zero, ui.Paint());
      if (list.isNotEmpty) _stroke(c, list.last);
    });
    atlas?.dispose();
    atlas = made;
  }

  void _stroke(ui.Canvas c, Touch t) {
    if (t.moves) return;
    final r = t.size * cell.longestSide, s = (t.strength * 2.55).round();
    void on(int x, int y, ui.Color color, ui.BlendMode mode, double width, double blur) {
      final path = ui.Path();
      for (var n = 0; n < t.length; n++) {
        final at = Offset(t.at[n * 2] * cell.width, t.at[n * 2 + 1] * cell.height);
        n == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
      }
      if (t.length == 1) path.relativeLineTo(.01, 0);
      c.save();
      c.translate(x * cell.width, y * cell.height);
      c.clipRect(Offset.zero & cell, doAntiAlias: false);
      c.drawPath(
        path,
        ui.Paint()
          ..color = color
          ..blendMode = mode
          ..style = ui.PaintingStyle.stroke
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round
          ..strokeWidth = math.max(1, r * 2 * width)
          ..isAntiAlias = blur > 0
          ..maskFilter = blur > 0 ? ui.MaskFilter.blur(ui.BlurStyle.normal, math.max(.4, r * blur)) : null,
      );
      c.restore();
    }

    const soft = (.62, .26);
    switch (t.tool) {
      case 'soft' || 'light' || 'shade':
        on(0, 0, ui.Color.fromARGB(255, t.tool == 'soft' ? s : 0, t.tool == 'light' ? s : 0, t.tool == 'shade' ? s : 0), ui.BlendMode.screen, soft.$1, soft.$2);
      case 'white' || 'matte' || 'crisp':
        on(
          1,
          0,
          ui.Color.fromARGB(255, t.tool == 'white' ? s : 0, t.tool == 'matte' ? s : 0, t.tool == 'crisp' ? s : 0),
          ui.BlendMode.screen,
          soft.$1,
          soft.$2,
        );
      case 'heal':
        final o = t.from!;
        int code(double v) => (v * 255).round().clamp(0, 255);
        on(0, 1, ui.Color.fromARGB(255, code(o[0] / .5 + .5), code(o[1] / .5 + .5), code(o[2] / 2)), ui.BlendMode.src, 1.9, 0);
        on(1, 1, ui.Color.fromARGB(255, s, 0, 0), ui.BlendMode.screen, .88, .14);
      case 'erase':
        for (final (x, y) in [(0, 0), (1, 0), (1, 1)]) {
          on(x, y, ui.Color.fromARGB(s, 0, 0, 0), ui.BlendMode.srcOver, .8, .2);
        }
    }
  }

  // ---- 잡티 지우기 ----

  /// 획 둘레와 가장 비슷하고 매끈한 자리를 찾는다. 찾은 값은 획에 담아 보내므로 친구 화면도 똑같다.
  List<double> patch(List<double> at, double r) {
    final (w, h) = pixelSize;
    final long = math.max(w, h).toDouble();
    (double, double, double)? px(Offset p) {
      final x = p.dx.round(), y = p.dy.round();
      if (x < 0 || y < 0 || x >= w || y >= h) return null;
      final i = (y * w + x) * 4;
      return (pixels[i].toDouble(), pixels[i + 1].toDouble(), pixels[i + 2].toDouble());
    }

    double lum((double, double, double) c) => .2126 * c.$1 + .7152 * c.$2 + .0722 * c.$3;
    final spots = [for (var i = 0; i < at.length; i += 2) Offset(at[i] * w, at[i + 1] * h)];
    final rim = [for (var i = 0; i < 12; i++) Offset.fromDirection(i * math.pi / 6, math.max(1.5, r * long * 1.25))];
    final inside = [Offset.zero, for (var i = 0; i < 8; i++) Offset.fromDirection(i * math.pi / 4, r * long * .6)];
    var best = double.infinity;
    var out = <double>[math.min(.24, r * 2.6), 0, 1];
    for (final far in [2.4, 3.2, 4.2]) {
      for (var a = 0; a < 16; a++) {
        // 셰이더가 읽는 8비트 값으로 미리 맞춰 둔다
        final d = Offset.fromDirection(a * math.pi / 8, math.min(.24, r * far));
        var here = 0.0, there = 0.0, rough = 0.0;
        var n = 0, ok = true;
        final pairs = <((double, double, double), (double, double, double))>[];
        for (final s in spots) {
          for (final q in rim) {
            final x = px(s + q), y = px(s + q + d * long);
            if (y == null) ok = false;
            if (x == null || y == null) continue;
            pairs.add((x, y));
            here += lum(x);
            there += lum(y);
            n++;
          }
        }
        if (!ok || n == 0) continue;
        final gain = (here / math.max(there, 1)).clamp(.75, 1.35), mean = there / n;
        for (final (x, y) in pairs) {
          rough += ((x.$1 - y.$1 * gain).abs() + (x.$2 - y.$2 * gain).abs() + (x.$3 - y.$3 * gain).abs()) / n;
        }
        for (final s in spots) {
          for (final q in inside) {
            final c = px(s + q + d * long);
            if (c != null) rough += (lum(c) - mean).abs() * 3 / (spots.length * inside.length);
          }
        }
        rough += (gain - 1).abs() * 40 + far;
        if (rough < best) {
          best = rough;
          double keep(double v) => double.parse(v.toStringAsFixed(4));
          out = [keep(d.dx), keep(d.dy), keep(gain)];
        }
      }
    }
    return out;
  }

  void dispose() {
    for (final i in [atlas, push, _under]) {
      i?.dispose();
    }
  }
}
