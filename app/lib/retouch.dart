import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Offset, Rect, Size;

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart' as ml;

import 'edits.dart';
import 'touch.dart';

/// 서버와 주고받는 얼굴 윤곽점의 순서와 개수
const _parts = [
  (ml.FaceContourType.face, 36),
  (ml.FaceContourType.leftEyebrowTop, 5),
  (ml.FaceContourType.leftEyebrowBottom, 5),
  (ml.FaceContourType.rightEyebrowTop, 5),
  (ml.FaceContourType.rightEyebrowBottom, 5),
  (ml.FaceContourType.leftEye, 16),
  (ml.FaceContourType.rightEye, 16),
  (ml.FaceContourType.upperLipTop, 11),
  (ml.FaceContourType.upperLipBottom, 9),
  (ml.FaceContourType.lowerLipTop, 9),
  (ml.FaceContourType.lowerLipBottom, 9),
  (ml.FaceContourType.noseBridge, 2),
  (ml.FaceContourType.noseBottom, 3),
  (ml.FaceContourType.leftCheek, 1),
  (ml.FaceContourType.rightCheek, 1),
];

/// 기기 안에서 가장 큰 얼굴의 윤곽을 찾는다. 사진을 밖으로 보내지 않는다. 얼굴이 없으면 빈 목록.
Future<List<double>> findFace(ui.Image image) async {
  final small = _scaled(image, 1280);
  final png = await small.toByteData(format: ui.ImageByteFormat.png);
  final w = small.width, h = small.height;
  small.dispose();
  final dir = await Directory.systemTemp.createTemp('face');
  final detector = ml.FaceDetector(options: ml.FaceDetectorOptions(enableContours: true, performanceMode: ml.FaceDetectorMode.accurate, minFaceSize: .08));
  try {
    final f = File('${dir.path}/p.png');
    await f.writeAsBytes(Uint8List.sublistView(png!));
    final found = await detector.processImage(ml.InputImage.fromFilePath(f.path));
    found.sort((a, b) => (b.boundingBox.width * b.boundingBox.height).compareTo(a.boundingBox.width * a.boundingBox.height));
    for (final face in found) {
      final out = <double>[];
      for (final (type, n) in _parts) {
        final pts = face.contours[type]?.points;
        if (pts == null || pts.length != n) break;
        for (final p in pts) {
          out
            ..add(double.parse((p.x / w).toStringAsFixed(4)))
            ..add(double.parse((p.y / h).toStringAsFixed(4)));
        }
      }
      if (out.length == 266) return out;
    }
    return const [];
  } finally {
    await detector.close();
    await dir.delete(recursive: true);
  }
}

/// 얼굴 하나. 좌표는 원본 기준 0..1.
class Face {
  Face(this.raw, this.src) {
    var i = 0;
    for (final (type, n) in _parts) {
      parts[type] = [for (var k = 0; k < n; k++, i += 2) Offset(raw[i] * src.width, raw[i + 1] * src.height)];
    }
    // 화면에서 왼쪽에 보이는 눈이 먼저
    final eyes = [parts[ml.FaceContourType.leftEye]!, parts[ml.FaceContourType.rightEye]!]..sort((a, b) => _mid(a).dx.compareTo(_mid(b).dx));
    final a = _mid(eyes[0]), b = _mid(eyes[1]);
    origin = (a + b) / 2;
    angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
    final xs = [for (final p in parts[ml.FaceContourType.face]!) _turn(p).dx];
    width = math.max(8, xs.reduce(math.max) - xs.reduce(math.min));
    eyePts = [for (final e in eyes) e.map(local).toList()];
  }
  final List<double> raw;
  final Size src;
  final parts = <ml.FaceContourType, List<Offset>>{};
  late final Offset origin;
  late final double angle, width;
  late final List<List<Offset>> eyePts;

  static Offset _mid(List<Offset> p) => p.reduce((a, b) => a + b) / p.length.toDouble();
  Offset _turn(Offset p) {
    final d = p - origin, c = math.cos(angle), s = math.sin(angle);
    return Offset(d.dx * c + d.dy * s, d.dy * c - d.dx * s);
  }

  /// 두 눈 사이가 (0, 0), 얼굴 폭이 1인 좌표
  Offset local(Offset p) => _turn(p) / width;
  List<Offset> _l(ml.FaceContourType t) => parts[t]!.map(local).toList();

  /// 손을 대고 있는 부분의 원래 윤곽 (원본 기준 0..1)
  List<List<Offset>> outline(String group) {
    List<Offset> n(ml.FaceContourType t) => [for (final p in parts[t]!) Offset(p.dx / src.width, p.dy / src.height)];
    List<Offset> ring(ml.FaceContourType t) => [...n(t), n(t).first];
    return switch (group) {
      '얼굴형' => [ring(ml.FaceContourType.face)],
      '눈' || '눈썹' => [ring(ml.FaceContourType.leftEye), ring(ml.FaceContourType.rightEye)],
      '코' => [n(ml.FaceContourType.noseBridge), n(ml.FaceContourType.noseBottom)],
      '입' => [
        [...n(ml.FaceContourType.upperLipTop), ...n(ml.FaceContourType.lowerLipBottom), n(ml.FaceContourType.upperLipTop).first],
      ],
      _ => const [],
    };
  }

  /// 얼굴 모양 바꾸기를 '어디를, 얼마나 넓게, 어느 쪽으로'의 목록으로 바꾼다. 하나에 숫자 8개.
  List<double> ops(Edits e) {
    final out = <double>[];
    double v(String k) => e.values[k]! / 100;
    void op(Offset at, double rx, double ry, {double dx = 0, double dy = 0, double sx = 0, double sy = 0}) =>
        out.addAll([at.dx, at.dy, rx, ry, dx, dy, sx / (1 + sx), sy / (1 + sy)]);

    final edge = _l(ml.FaceContourType.face);
    final eye = [for (final p in eyePts) _mid(p)];
    final eyeW = eyePts.map((p) => p.map((o) => o.dx).reduce(math.max) - p.map((o) => o.dx).reduce(math.min)).reduce(math.max);
    final lips = [..._l(ml.FaceContourType.upperLipTop), ..._l(ml.FaceContourType.lowerLipBottom)];
    final mouth = Rect.fromLTRB(
      lips.map((o) => o.dx).reduce(math.min),
      lips.map((o) => o.dy).reduce(math.min),
      lips.map((o) => o.dx).reduce(math.max),
      lips.map((o) => o.dy).reduce(math.max),
    );
    final tip = _l(ml.FaceContourType.noseBottom), wing = [...tip]..sort((a, b) => a.dx.compareTo(b.dx));
    final bridge = _mid(_l(ml.FaceContourType.noseBridge));
    final top = edge.reduce((a, b) => a.dy < b.dy ? a : b), low = edge.reduce((a, b) => a.dy > b.dy ? a : b);

    /// 얼굴선에서 높이 y에 가장 가까운 점. side는 -1 왼쪽, 1 오른쪽
    Offset side(double y, int s) => edge.where((o) => o.dx * s > 0).reduce((a, b) => (a.dy - y).abs() < (b.dy - y).abs() ? a : b);

    final brows = [
      _mid([..._l(ml.FaceContourType.leftEyebrowTop), ..._l(ml.FaceContourType.leftEyebrowBottom)]),
      _mid([..._l(ml.FaceContourType.rightEyebrowTop), ..._l(ml.FaceContourType.rightEyebrowBottom)]),
    ]..sort((a, b) => a.dx.compareTo(b.dx));
    if (v('small') != 0) op(Offset(0, (top.dy + low.dy) / 2), .95, 1.15, sx: .16 * v('small'), sy: .16 * v('small'));
    for (final s in [-1, 1]) {
      final i = s < 0 ? 0 : 1, d = s.toDouble();
      if (v('temple') != 0) op(side(eye[i].dy - .16, s), .24, .26, dx: d * .035 * v('temple'));
      if (v('bup') != 0 || v('bgap') != 0) op(brows[i], .24, .12, dx: d * .026 * v('bgap'), dy: -.026 * v('bup'));
      if (v('btail') != 0) op(brows[i] + Offset(d * .11, 0), .13, .11, dy: -.028 * v('btail'));
      if (v('slim') != 0) op(side(mouth.center.dy, s), .30, .50, dx: -d * .075 * v('slim'));
      if (v('jaw') != 0) op(side((mouth.bottom + low.dy) / 2, s), .23, .26, dx: -d * .05 * v('jaw'), dy: -.012 * v('jaw'));
      if (v('cheek') != 0) op(side(tip[1].dy * .72, s), .28, .30, dx: -d * .06 * v('cheek'));
      if (v('eye') != 0) op(eye[i], eyeW * .95, eyeW * .85, sx: .28 * v('eye'), sy: .40 * v('eye'));
      if (v('etall') != 0) op(eye[i], eyeW * .8, eyeW * .6, sy: .42 * v('etall'));
      if (v('ewide') != 0) op(eye[i], eyeW * .95, eyeW * .6, sx: .26 * v('ewide'));
      if (v('inner') != 0) {
        op(eyePts[i].reduce((a, b) => a.dx * s < b.dx * s ? a : b), eyeW * .42, eyeW * .34, dx: -d * .026 * v('inner'), dy: .006 * v('inner'));
      }
      if (v('gap') != 0) op(eye[i], eyeW * 1.05, eyeW, dx: d * .045 * v('gap'));
      if (v('tail') != 0) {
        op(eyePts[i].reduce((a, b) => a.dx * s > b.dx * s ? a : b), eyeW * .62, eyeW * .55, dy: -.032 * v('tail'), dx: d * .008 * v('tail'));
      }
      if (v('iris') != 0) op(eye[i], eyeW * .36, eyeW * .36, sx: .30 * v('iris'), sy: .30 * v('iris'));
      if (v('nose') != 0) op(i == 0 ? wing.first : wing.last, .13, .13, dx: -d * .034 * v('nose'));
      if (v('smile') != 0) op(Offset(s < 0 ? mouth.left : mouth.right, mouth.center.dy), .15, .13, dx: d * .012 * v('smile'), dy: -.036 * v('smile'));
    }
    if (v('forehead') != 0) op(top, .62, .36, dy: .09 * v('forehead'));
    if (v('chin') != 0) op(low, .42, .21, dy: .055 * v('chin'));
    if (v('bridge') != 0) op(Offset(bridge.dx, (bridge.dy + tip[1].dy) / 2 * .8), .13, .34, sx: -.32 * v('bridge'));
    if (v('tip') != 0) op(tip[1] + const Offset(0, -.035), .12, .11, sx: -.26 * v('tip'), sy: -.12 * v('tip'));
    if (v('philtrum') != 0) op(mouth.center + const Offset(0, .02), .32, .19, dy: .035 * v('philtrum'));
    if (v('nlen') != 0) op(tip[1], .24, .22, dy: .045 * v('nlen'));
    if (v('mouth') != 0) op(mouth.center, mouth.width * .95, mouth.width * .7, sx: .30 * v('mouth'), sy: .30 * v('mouth'));
    if (v('full') != 0) op(mouth.center, mouth.width * .85, math.max(.14, mouth.height * 1.35), sy: .42 * v('full'));
    return out;
  }
}

/// 사진 한 장을 보정하려고 미리 만들어 두는 것들
class Retouch {
  Retouch._(this.base, this.soft, this.mask, this.paint, this.more, this.face, this.skin, this.auto, this.size, this.touch);

  /// 화면용으로 줄인 원본
  final ui.Image base;
  final ui.Image soft, mask, paint, more;
  final TouchLayer touch;
  final Face? face;
  final List<double> skin, auto; // 피부 평균색·밝기 / 색 배율 rgb, 어두운 끝, 밝은 끝
  final Size size;

  static ui.FragmentProgram? _program, _softProgram;

  static Future<Retouch> build(ui.Image src, List<double>? points) async {
    _program ??= await ui.FragmentProgram.fromAsset('shaders/retouch.frag');
    _softProgram ??= await ui.FragmentProgram.fromAsset('shaders/soft.frag');
    final size = Size(src.width.toDouble(), src.height.toDouble());
    final face = points != null && points.length == 266 ? Face(points, size) : null;
    final base = _scaled(src, 2048), small = _scaled(src, 1024), tiny = _scaled(small, 160), half = _scaled(small, 768);
    final seen = (await half.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!, seenSize = (half.width, half.height);
    half.dispose();
    final px = (await tiny.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
    final (skin, auto) = _look(Uint8List.sublistView(px), tiny.width, tiny.height, face);
    tiny.dispose();
    final k = small.width / size.width;
    final radius = math.max(3.0, (face?.width ?? size.shortestSide * .35) * k * .055);
    final once = _soften(small, radius, .14), soft = _soften(once, radius * .6, .09);
    small.dispose();
    once.dispose();
    final (mask, paint, more) = _masks(size, face);
    return Retouch._(base, soft, mask, paint, more, face, skin, auto, size, TouchLayer(size, Uint8List.sublistView(seen), seenSize));
  }

  /// [src]와 같은 좌표계(px)에서 쓰는 붓. [tex]는 원본이나 줄인 원본.
  ui.Paint brush(ui.Image tex, Edits e) {
    final s = _program!.fragmentShader();
    final w = tex.width.toDouble(), h = tex.height.toDouble(), k = w / size.width;
    final f = face, ops = f == null || !e.warps ? const <double>[] : f.ops(e);
    final o = f?.origin ?? Offset(size.width / 2, size.height * .42), a = f?.angle ?? 0;
    touch.update(e.touches);
    double makeup(String key) => f == null ? 0 : e.fx(key);
    // 얼굴이 없으면 AI가 벽이나 나무를 피부로 착각할 수 있어 손으로 준 값만 쓴다
    double skinFx(String key) => f == null ? (e.values[key] ?? 0) / 100 : e.fx(key);
    final u = <double>[
      w, h, o.dx * k, o.dy * k, math.cos(a), math.sin(a), //
      (f?.width ?? size.shortestSide * .5) * k, ops.length / 8, //
      ...skin,
      skinFx('smooth'), skinFx('spot'), skinFx('tone'), makeup('dark'), //
      skinFx('red'), skinFx('oil'), makeup('hair'), makeup('light'), //
      e.fx('detail'), makeup('lip'), makeup('blush'), makeup('brow'), //
      auto[0], auto[1], auto[2], e.fx('color'), auto[3], auto[4], //
      makeup('fold'), makeup('teeth'), makeup('clear'), makeup('aegyo'), //
      makeup('lid'), makeup('liner'), makeup('contour'), makeup('glow'), //
      e.touches.isEmpty || touch.atlas == null ? 0 : 1, touch.moved && e.touches.isNotEmpty ? 1 : 0, touch.gw.toDouble(), touch.gh.toDouble(), //
      ...ops,
    ];
    final total = 42 + 80 * 4;
    for (var i = 0; i < total; i++) {
      s.setFloat(i, i < u.length ? u[i] : 0);
    }
    s
      ..setImageSampler(0, tex, filterQuality: ui.FilterQuality.low)
      ..setImageSampler(1, soft, filterQuality: ui.FilterQuality.low)
      ..setImageSampler(2, mask, filterQuality: ui.FilterQuality.low)
      ..setImageSampler(3, paint, filterQuality: ui.FilterQuality.low)
      ..setImageSampler(4, more, filterQuality: ui.FilterQuality.low)
      ..setImageSampler(5, touch.atlas ?? mask, filterQuality: ui.FilterQuality.low)
      ..setImageSampler(6, touch.push ?? mask, filterQuality: ui.FilterQuality.none);
    return ui.Paint()..shader = s;
  }

  /// 화면에 보이는 점 [p](원본 기준 0..1)에 원본의 어느 점이 와 있는지. 앞은 얼굴 보정만, 뒤는 밀기까지 거슬러 간 자리.
  (Offset, Offset) under(Offset p, Edits e) {
    var at = p;
    final f = face;
    if (f != null && e.warps) {
      final ops = f.ops(e), q = f.local(Offset(p.dx * size.width, p.dy * size.height));
      var moved = Offset.zero;
      for (var i = 0; i < ops.length; i += 8) {
        final v = q - Offset(ops[i], ops[i + 1]);
        final t = math.max(0.0, 1 - math.pow(v.dx / ops[i + 2], 2) - math.pow(v.dy / ops[i + 3], 2));
        moved += Offset(ops[i + 4] + v.dx * ops[i + 6], ops[i + 5] + v.dy * ops[i + 7]) * (t * t).toDouble();
      }
      final c = math.cos(f.angle), s = math.sin(f.angle);
      at -= Offset((moved.dx * c - moved.dy * s) * f.width / size.width, (moved.dx * s + moved.dy * c) * f.width / size.height);
    }
    touch.update(e.touches);
    return (at, touch.source(at));
  }

  void dispose() {
    for (final i in [base, soft, mask, paint, more]) {
      i.dispose();
    }
    touch.dispose();
  }

  static ui.Image _soften(ui.Image src, double radius, double range) {
    final s = _softProgram!.fragmentShader();
    final w = src.width.toDouble(), h = src.height.toDouble();
    for (final (i, v) in [w, h, radius, range].indexed) {
      s.setFloat(i, v);
    }
    s.setImageSampler(0, src, filterQuality: ui.FilterQuality.low);
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w, h), ui.Paint()..shader = s);
    final p = rec.endRecording(), out = p.toImageSync(src.width, src.height);
    p.dispose();
    s.dispose();
    return out;
  }

  /// 피부 평균색과, 색을 맞추는 데 쓸 밝기 범위
  static (List<double>, List<double>) _look(Uint8List px, int w, int h, Face? face) {
    final hist = List.filled(256, 0), all = [0.0, 0.0, 0.0], sum = [0.0, 0.0, 0.0];
    var n = 0, skins = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4, r = px[i], g = px[i + 1], b = px[i + 2];
        final l = .2126 * r + .7152 * g + .0722 * b;
        hist[l.round().clamp(0, 255)]++;
        n++;
        all[0] += r;
        all[1] += g;
        all[2] += b;
        if (face != null) {
          // 두 볼과 코 둘레
          final q = face.local(Offset((x + .5) / w * face.src.width, (y + .5) / h * face.src.height));
          if (q.dx.abs() > .36 || q.dy < .1 || q.dy > .52) continue;
        }
        final cb = 128 - .169 * r - .331 * g + .5 * b, cr = 128 + .5 * r - .419 * g - .081 * b;
        if (cb < 77 || cb > 130 || cr < 131 || cr > 176 || l < 45) continue;
        skins++;
        sum[0] += r;
        sum[1] += g;
        sum[2] += b;
      }
    }
    final c = skins > 12 ? [for (final v in sum) v / skins / 255] : [.80, .62, .53];
    int at(double part) {
      var left = n * part;
      for (var i = 0; i < 256; i++) {
        if ((left -= hist[i]) < 0) return i;
      }
      return 255;
    }

    final lo = math.min(at(.004) / 255 * .8, .10), hi = math.max(at(.992) / 255, .78);
    final mean = (all[0] + all[1] + all[2]) / 3;
    final gain = [for (final v in all) math.pow(mean / math.max(v, 1), .28).toDouble().clamp(.92, 1.08)];
    return ([...c, .2126 * c[0] + .7152 * c[1] + .0722 * c[2]], [...gain, lo, hi]);
  }

  static (ui.Image, ui.Image, ui.Image) _masks(Size size, Face? face) {
    final k = math.min(1.0, 900 / size.longestSide);
    final w = math.max(1, (size.width * k).round()), h = math.max(1, (size.height * k).round());
    final full = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    ui.Image draw(void Function(ui.Canvas) f) {
      final rec = ui.PictureRecorder(), c = ui.Canvas(rec);
      f(c);
      final p = rec.endRecording(), out = p.toImageSync(w, h);
      p.dispose();
      return out;
    }

    if (face == null) {
      return (
        draw((c) => c.drawRect(full, ui.Paint()..color = const ui.Color(0xffff0000))),
        draw((c) => c.drawRect(full, ui.Paint()..color = const ui.Color(0xff000000))),
        draw((c) => c.drawRect(full, ui.Paint()..color = const ui.Color(0xff000000))),
      );
    }
    final fw = face.width * k;
    ui.Path poly(List<Offset> p) => ui.Path()..addPolygon([for (final o in p) o * k], true);
    List<Offset> part(ml.FaceContourType t) => face.parts[t]!;
    ui.Paint ink(int color, double blur, {ui.BlendMode mode = ui.BlendMode.plus, double grow = 0}) => ui.Paint()
      ..color = ui.Color(color)
      ..blendMode = mode
      ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, math.max(.3, fw * blur));
    void thick(ui.Canvas c, ui.Path p, ui.Paint paint, double width) => c.drawPath(
      p,
      paint
        ..style = ui.PaintingStyle.stroke
        ..strokeJoin = ui.StrokeJoin.round
        ..strokeWidth = fw * width,
    );

    final lipUp = poly([...part(ml.FaceContourType.upperLipTop), ...part(ml.FaceContourType.upperLipBottom).reversed]);
    final lipLow = poly([...part(ml.FaceContourType.lowerLipTop), ...part(ml.FaceContourType.lowerLipBottom)]);
    final mouth = poly([...part(ml.FaceContourType.upperLipTop), ...part(ml.FaceContourType.lowerLipBottom)]);
    final eyes = [poly(part(ml.FaceContourType.leftEye)), poly(part(ml.FaceContourType.rightEye))];
    final brows = [
      poly([...part(ml.FaceContourType.leftEyebrowTop), ...part(ml.FaceContourType.leftEyebrowBottom).reversed]),
      poly([...part(ml.FaceContourType.rightEyebrowTop), ...part(ml.FaceContourType.rightEyebrowBottom).reversed]),
    ];
    final oval = poly(part(ml.FaceContourType.face));
    // 얼굴 좌표를 그림 좌표로
    void inFace(ui.Canvas c, void Function() f) {
      c.save();
      c.translate(face.origin.dx * k, face.origin.dy * k);
      c.rotate(face.angle);
      c.scale(fw);
      f();
      c.restore();
    }

    final mask = draw((c) {
      c.drawRect(full, ui.Paint()..color = const ui.Color(0xff000000));
      // 얼굴에서 목과 어깨까지만 피부로 본다
      inFace(
        c,
        () => c.drawCircle(
          const Offset(0, .5),
          2.6,
          ui.Paint()
            ..shader = ui.Gradient.radial(const Offset(0, .5), 2.6, const [ui.Color(0xffff0000), ui.Color(0xffff0000), ui.Color(0xff000000)], [0, .6, 1]),
        ),
      );
      for (final p in [...eyes, ...brows, mouth]) {
        c.drawPath(p, ink(0xff00ffff, .012, mode: ui.BlendMode.multiply));
        thick(c, p, ink(0xff00ffff, .010, mode: ui.BlendMode.multiply), .035);
      }
      thick(
        c,
        ui.Path()..addPolygon([for (final o in part(ml.FaceContourType.noseBottom)) o * k], false),
        ink(0xff00ffff, .012, mode: ui.BlendMode.multiply),
        .11,
      );
      for (final p in [lipUp, lipLow]) {
        c.drawPath(p, ink(0xff00ff00, .008));
      }
      for (final e in face.eyePts) {
        final m = e.reduce((a, b) => a + b) / e.length.toDouble();
        final wide = e.map((o) => o.dx).reduce(math.max) - e.map((o) => o.dx).reduce(math.min);
        inFace(
          c,
          () => c.drawOval(
            Rect.fromCenter(center: m + Offset(0, wide * .52), width: wide * 1.05, height: wide * .36),
            ui.Paint()
              ..color = const ui.Color(0xff0000ff)
              ..blendMode = ui.BlendMode.plus
              ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, wide * .10),
          ),
        );
      }
      // 눈은 다크서클 보정에서 뺀다
      for (final p in eyes) {
        c.drawPath(p, ink(0xffffff00, .008, mode: ui.BlendMode.multiply));
      }
    });
    final paint = draw((c) {
      c.drawRect(full, ui.Paint()..color = const ui.Color(0xff000000));
      for (final t in [ml.FaceContourType.leftCheek, ml.FaceContourType.rightCheek]) {
        final q = face.local(part(t).first);
        inFace(
          c,
          () => c.drawOval(
            Rect.fromCenter(center: q + Offset(q.dx * .12, -.02), width: .24, height: .17),
            ui.Paint()
              ..color = const ui.Color(0xffff0000)
              ..blendMode = ui.BlendMode.plus
              ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, .085),
          ),
        );
      }
      for (final p in brows) {
        c.drawPath(p, ink(0xff00ff00, .009));
      }
      c.drawPath(oval, ink(0xff0000ff, .03));
    });
    return (mask, paint, _more(face, k, w, h));
  }

  /// 2x2 칸: 왼쪽 위 (팔자주름, 치아, 눈 흰자), 오른쪽 위 (섀도, 아이라인, 애교살 밝은 곳), 왼쪽 아래 (윤곽, 하이라이트, 애교살 그늘)
  static ui.Image _more(Face face, double k, int w, int h) {
    final rec = ui.PictureRecorder(), c = ui.Canvas(rec);
    c.drawColor(const ui.Color(0xff000000), ui.BlendMode.src);
    void at(int x, int y, void Function() f) {
      c.save();
      c.translate(x * w.toDouble(), y * h.toDouble());
      c.clipRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), doAntiAlias: false);
      c.translate(face.origin.dx * k, face.origin.dy * k);
      c.rotate(face.angle);
      c.scale(face.width * k);
      f();
      c.restore();
    }

    ui.Paint ink(int color, double blur, {double? line, ui.BlendMode mode = ui.BlendMode.plus}) => ui.Paint()
      ..color = ui.Color(0xff000000 | color)
      ..blendMode = mode
      ..style = line == null ? ui.PaintingStyle.fill : ui.PaintingStyle.stroke
      ..strokeWidth = line ?? 0
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, blur);
    ui.Path open(List<Offset> p) => ui.Path()..addPolygon(p, false);
    ui.Path shut(List<Offset> p) => ui.Path()..addPolygon(p, true);
    const r = 0xff0000, g = 0x00ff00, b = 0x0000ff;

    final wing = face._l(ml.FaceContourType.noseBottom)..sort((a, b) => a.dx.compareTo(b.dx));
    final lip = face._l(ml.FaceContourType.upperLipTop)..sort((a, b) => a.dx.compareTo(b.dx));
    final low = face._l(ml.FaceContourType.lowerLipBottom);
    final edge = face._l(ml.FaceContourType.face), chin = edge.reduce((a, b) => a.dy > b.dy ? a : b);
    final brow = face._l(ml.FaceContourType.leftEyebrowTop).map((o) => o.dy).reduce(math.min);
    final eyes = [
      for (final e in face.eyePts)
        () {
          final x = [...e]..sort((a, b) => a.dx.compareTo(b.dx)), a = x.first, z = x.last;
          double line(Offset o) => a.dy + (z.dy - a.dy) * (o.dx - a.dx) / math.max(.001, z.dx - a.dx);
          return (
            all: e,
            up: [
              a,
              for (final o in x)
                if (o != a && o != z && o.dy < line(o)) o,
              z,
            ],
            down: [
              a,
              for (final o in x)
                if (o != a && o != z && o.dy >= line(o)) o,
              z,
            ],
            wide: z.dx - a.dx,
          );
        }(),
    ];

    at(0, 0, () {
      for (final (s, nose, mouth) in [(-1.0, wing.first, lip.first), (1.0, wing.last, lip.last)]) {
        final from = nose + Offset(s * .035, -.015), to = mouth + Offset(s * .055, .0);
        final path = ui.Path()
          ..moveTo(from.dx, from.dy)
          ..quadraticBezierTo(to.dx, (from.dy + to.dy) / 2 - .01, to.dx, to.dy);
        c.drawPath(path, ink(r, .018, line: .045));
      }
      c.drawPath(shut([...face._l(ml.FaceContourType.upperLipBottom), ...face._l(ml.FaceContourType.lowerLipTop)]), ink(g, .006));
      for (final e in eyes) {
        c.drawPath(shut(e.all), ink(b, .004));
      }
    });
    at(1, 0, () {
      for (final e in eyes) {
        final s = e.up.first.dx + e.up.last.dx < 0 ? -1.0 : 1.0, w = e.wide;
        List<Offset> by(List<Offset> l, double y) => [for (final o in l) o + Offset(0, w * y)];
        c.drawPath(open(by(e.up, -.12)), ink(r, w * .10, line: w * .26));
        c.drawPath(shut(e.all), ink(g | b, w * .02, mode: ui.BlendMode.multiply));
        final outer = s < 0 ? e.up.first : e.up.last, tail = outer + Offset(s * w * .16, -w * .07);
        c.drawPath(open(s < 0 ? [tail, ...e.up] : [...e.up, tail]), ink(g, w * .022, line: w * .055));
        // 양 끝은 빼고 가운데만 도톰하게
        final mid = [
          for (final o in e.down)
            if ((o.dx - e.down.first.dx) > w * .14 && (e.down.last.dx - o.dx) > w * .14) o,
        ];
        if (mid.length > 1) c.drawPath(open(by(mid, .13)), ink(b, w * .045, line: w * .11));
      }
    });
    at(0, 1, () {
      for (final s in [-1.0, 1.0]) {
        final side = [
          for (final o in edge)
            if (o.dx * s > .1 && o.dy > .16 && o.dy < chin.dy - .04) Offset(o.dx * .97, o.dy),
        ]..sort((a, b) => a.dy.compareTo(b.dy));
        if (side.length > 1) c.drawPath(open(side), ink(r, .045, line: .11));
        c.drawPath(open([Offset(s * .055, brow + .16), Offset(s * .05, wing[1].dy - .10)]), ink(0x700000, .016, line: .022));
        // 광대 위
        c.drawPath(open([Offset(s * .24, .135), Offset(s * .36, .075)]), ink(0x00d000, .03, line: .045));
      }
      c.drawPath(open([const Offset(0, .02), Offset(0, wing[1].dy - .07)]), ink(g, .014, line: .02));
      c.drawPath(open([Offset(-.06, brow - .13), Offset(.06, brow - .13)]), ink(0x008000, .05, line: .10));
      c.drawPath(
        open([Offset(-.02, (low.map((o) => o.dy).reduce(math.max) + chin.dy) / 2), Offset(.02, (low.map((o) => o.dy).reduce(math.max) + chin.dy) / 2)]),
        ink(0x009000, .025, line: .04),
      );
      for (final e in eyes) {
        final w = e.wide;
        final mid = [
          for (final o in e.down)
            if ((o.dx - e.down.first.dx) > w * .14 && (e.down.last.dx - o.dx) > w * .14) o + Offset(0, w * .24),
        ];
        if (mid.length > 1) c.drawPath(open(mid), ink(b, w * .03, line: w * .035));
      }
    });
    final p = rec.endRecording(), out = p.toImageSync(w * 2, h * 2);
    p.dispose();
    return out;
  }
}

ui.Image _scaled(ui.Image src, double edge) {
  final k = math.min(1.0, edge / math.max(src.width, src.height));
  final w = math.max(1, (src.width * k).round()), h = math.max(1, (src.height * k).round());
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawImageRect(
    src,
    Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final p = rec.endRecording(), out = p.toImageSync(w, h);
  p.dispose();
  return out;
}
