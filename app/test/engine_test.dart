import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_together/edits.dart';
import 'package:photo_together/render.dart';
import 'package:photo_together/retouch.dart';
import 'package:photo_together/room.dart';
import 'package:photo_together/touch.dart';

import 'face.dart';

Future<(ui.Image, Uint8List)> sample(int w, int h) async {
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      px.setAll((y * w + x) * 4, [(x * 7 + y) & 255, (y * 5) & 255, (x ^ y) & 255, 255]);
    }
  }
  final b = await ui.ImmutableBuffer.fromUint8List(px);
  final d = ui.ImageDescriptor.raw(b, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
  return ((await (await d.instantiateCodec()).getNextFrame()).image, px);
}

int maxDiff(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var m = 0;
  for (var i = 0; i < a.length; i++) {
    final d = (a[i] - b[i]).abs();
    if (d > m) m = d;
  }
  return m;
}

void main() {
  test('서버와 앱의 보정 항목이 같다', () {
    final js = File('../server/schema.js').readAsStringSync();
    final min = RegExp(r'const MIN = \{(.*?)\};', dotAll: true).firstMatch(js)![1]!;
    expect({for (final m in RegExp(r'(\w+): (-?\d+)').allMatches(min)) m[1]!: double.parse(m[2]!)}, {for (final a in everything) a.key: a.min});
    final ai = RegExp(r"AIS = \[(.*?)\]").firstMatch(js)![1]!;
    expect(RegExp(r"'(\w+)'").allMatches(ai).map((m) => m[1]).toList(), ['none', ...ais.keys]);
    final f = RegExp(r"FILTERS = \[(.*?)\]").firstMatch(js)![1]!;
    expect(RegExp(r"'(\w+)'").allMatches(f).map((m) => m[1]).toList(), filters.keys.toList());
    final t = RegExp(r"TOOLS = \[(.*?)\]").firstMatch(js)![1]!;
    expect(RegExp(r"'(\w+)'").allMatches(t).map((m) => m[1]).toList(), [...touchTools.keys, 'back']);
    final r = RegExp(r"REACTS = \[(.*?)\]").firstMatch(js)![1]!;
    expect(RegExp(r"'(.+?)'").allMatches(r).map((m) => m[1]).toList(), reacts);
    expect(js, contains('MAX_TOUCHES = ${Touch.limit}'));
    expect(js, contains('MAX_POINTS = ${Touch.most}'));
  });

  test('초대 링크와 코드', () {
    final s = Uri.parse('http://a.test:1');
    expect(parseInvite('같이 하자! http://192.168.0.5:4870/r/abcd2345', null), (Uri.parse('http://192.168.0.5:4870'), 'abcd2345'));
    expect(parseInvite(' ABCD2345 ', s), (s, 'abcd2345'));
    expect(parseInvite('abcd2345', null), null);
    expect(parseInvite('abc', s), null);
  });

  testWidgets('보정이 없으면 원본 해상도와 픽셀 그대로', (t) async {
    await t.runAsync(() async {
      final r = await Renderer.load();
      final (src, px) = await sample(1500, 1100);
      final out = await renderFull(r, src, Edits());
      expect((out.width, out.height), (1500, 1100));
      expect(maxDiff(out.rgba, px), lessThanOrEqualTo(1));
    });
  });

  testWidgets('조각으로 나눠도 이음새가 없다', (t) async {
    await t.runAsync(() async {
      final r = await Renderer.load();
      final (src, _) = await sample(700, 500);
      final e = Edits()
        ..set('sharpen', 80)
        ..set('vignette', -70)
        ..set('filter', 'film')
        ..set('exposure', 20);
      final a = await renderFull(r, src, e, tile: 4096), b = await renderFull(r, src, e, tile: 200);
      expect(maxDiff(a.rgba, b.rgba), lessThanOrEqualTo(1));
      expect(maxDiff(a.rgba, (await renderFull(r, src, Edits())).rgba), greaterThan(20));
    });
  });

  testWidgets('회전, 뒤집기, 자르기 위치가 정확하다', (t) async {
    await t.runAsync(() async {
      final r = await Renderer.load();
      final (src, px) = await sample(300, 200);
      final e = Edits()..geo = const Geo(crop: ui.Rect.fromLTWH(0.1, 0.2, 0.5, 0.5)).turned().flipped();
      final out = await renderFull(r, src, e);
      expect((out.width, out.height), (100, 150));
      // 자르기(30,40,150x100) -> 시계 방향 90도 -> 좌우 뒤집기: (x,y) = 원본(30+y, 40+x)
      for (final (x, y) in [(0, 0), (99, 0), (0, 149), (37, 81)]) {
        final o = (y * 100 + x) * 4, s = ((40 + x) * 300 + 30 + y) * 4;
        expect(maxDiff(out.rgba.sublist(o, o + 4), px.sublist(s, s + 4)), lessThanOrEqualTo(1), reason: '$x,$y');
      }
    });
  });

  testWidgets('얼굴·피부 보정: 0이면 그대로, 켜면 그 자리만, 조각 이음새 없음', (t) async {
    await t.runAsync(() async {
      final r = await Renderer.load();
      const n = 400;
      // 피부색 바탕에 잡티와 잔무늬
      final px = Uint8List(n * n * 4);
      for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
          final spot = (x - 170) * (x - 170) + (y - 230) * (y - 230) < 9, g = (x * 13 + y * 7) % 9;
          px.setAll((y * n + x) * 4, spot ? [120, 78, 66, 255] : [205 + g + x ~/ 20, 160 + g, 138 + g, 255]);
        }
      }
      final d = ui.ImageDescriptor.raw(await ui.ImmutableBuffer.fromUint8List(px), width: n, height: n, pixelFormat: ui.PixelFormat.rgba8888);
      final src = (await (await d.instantiateCodec()).getNextFrame()).image;
      final fx = await Retouch.build(src, fakeFace());
      expect(fx.face, isNotNull);
      int at(Rendered o, int x, int y) => o.rgba[(y * n + x) * 4 + 1];

      expect(maxDiff((await renderFull(r, src, Edits(), fx: fx)).rgba, px), lessThanOrEqualTo(1));

      final spot = await renderFull(r, src, Edits()..set('spot', 100), fx: fx);
      expect(px[(230 * n + 170) * 4 + 1], 78);
      expect(at(spot, 170, 230), greaterThan(140), reason: '잡티가 피부색으로 덮인다');

      final every = Edits();
      for (final a in [...skins, for (final g in faces.values) ...g]) {
        every.set(a.key, 60);
      }
      every
        ..set('ai', 'all')
        ..set('geo', const Geo(angle: 4).turned().toJson());
      final a = await renderFull(r, src, every, fx: fx, tile: 4096), b = await renderFull(r, src, every, fx: fx, tile: 130);
      expect(maxDiff(a.rgba, b.rgba), lessThanOrEqualTo(2));

      // 항목마다 실제로 화소가 달라지고, 얼굴 모양은 얼굴에서 먼 곳을 건드리지 않는다
      final (busy, raw) = await sample(n, n);
      final fx2 = await Retouch.build(busy, fakeFace());
      for (final a in [
        for (final g in faces.entries)
          for (final a in g.value)
            if (a.min < 0) a,
      ]) {
        final o = (await renderFull(r, busy, Edits()..set(a.key, 100), fx: fx2)).rgba;
        expect(maxDiff(o, raw), greaterThan(30), reason: a.name);
        for (final (x, y) in [(2, 2), (397, 2), (2, 397), (397, 397)]) {
          final i = (y * n + x) * 4;
          expect(maxDiff(o.sublist(i, i + 4), raw.sublist(i, i + 4)), lessThanOrEqualTo(1), reason: '${a.name} $x,$y');
        }
      }
      for (final k in ['smooth', 'tone', 'lip', 'blush', 'brow', 'aegyo', 'clear', 'lid', 'liner', 'contour', 'glow']) {
        expect(maxDiff((await renderFull(r, src, Edits()..set(k, 100), fx: fx)).rgba, px), greaterThan(5), reason: k);
      }
      for (final k in ais.keys) {
        expect(maxDiff((await renderFull(r, src, Edits()..set('ai', k), fx: fx)).rgba, px), greaterThan(3), reason: k);
      }
      // 얼굴이 없는 사진에서도 피부 보정은 된다
      final bare = await Retouch.build(src, const []);
      expect(bare.face, isNull);
      for (final k in ['skin', 'light', 'hair']) {
        expect(maxDiff((await renderFull(r, src, Edits()..set('ai', k), fx: bare)).rgba, px), lessThanOrEqualTo(1), reason: '얼굴 없이 AI $k');
      }
      expect(at(await renderFull(r, src, Edits()..set('spot', 100), fx: bare), 170, 230), greaterThan(140));
    });
  });

  testWidgets('터치 보정: 손댄 곳만 바뀌고, 지우면 원본으로 돌아온다', (t) async {
    await t.runAsync(() async {
      final r = await Renderer.load();
      const n = 400;
      final px = Uint8List(n * n * 4);
      for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
          final spot = (x - 170) * (x - 170) + (y - 230) * (y - 230) < 16, g = (x * 13 + y * 7) % 9, line = (x - 300).abs() < 2;
          px.setAll((y * n + x) * 4, spot || line ? [90, 60, 50, 255] : [205 + g, 160 + g, 138 + g, 255]);
        }
      }
      final d = ui.ImageDescriptor.raw(await ui.ImmutableBuffer.fromUint8List(px), width: n, height: n, pixelFormat: ui.PixelFormat.rgba8888);
      final src = (await (await d.instantiateCodec()).getNextFrame()).image;
      final fx = await Retouch.build(src, const []);
      Future<Rendered> draw(List<Touch> l, {int tile = 4096}) {
        final e = Edits();
        for (final t in l) {
          e.set(touchKey(e.touches.keys), t.toJson());
        }
        return renderFull(r, src, e, fx: fx, tile: tile);
      }

      int at(Rendered o, int x, int y) => o.rgba[(y * n + x) * 4 + 1];
      int off(Rendered o, int x, int y) => (at(o, x, y) - px[(y * n + x) * 4 + 1]).abs();

      // 잡티 지우기
      const p = [170 / 400, 230 / 400];
      final from = fx.touch.patch(p, .025), healed = await draw([Touch('heal', .025, 100, p, from)]);
      expect(at(healed, 170, 230), greaterThan(150), reason: '$from');
      expect(off(healed, 200, 230), lessThanOrEqualTo(1));

      // 밀기: x=300의 세로줄이 y=200에서 오른쪽으로 밀리고 멀리는 그대로
      final push = Touch('push', .1, 100, [300 / 400, .5, 310 / 400, .5, 320 / 400, .5]);
      final a = await draw([push]), b = await draw([push], tile: 130);
      expect(at(a, 300, 200), greaterThan(140));
      final moved = [for (var x = 300; x < 335; x++) x].reduce((u, v) => at(a, u, 200) < at(a, v, 200) ? u : v);
      expect(moved, inInclusiveRange(308, 321));
      expect(at(a, 300, 100), 60);
      expect(maxDiff(a.rgba, b.rgba), lessThanOrEqualTo(2));
      // 화면에서 줄이 보이는 곳을 누르면 원본의 줄 자리로 거슬러 간다
      expect(fx.under(ui.Offset(moved / 400, .5), Edits()..set('t_000000000aaa', push.toJson())).$2.dx * 400, closeTo(300, 3));
      // 지우개로 여러 번 문지르면 제자리
      final back = await draw([
        push,
        Touch('back', .3, 100, [
          for (var i = 0; i < 40; i++) ...[.77, .5],
        ]),
      ]);
      expect(at(back, 300, 200), lessThan(90));

      // 칠하기는 문지른 곳만
      for (final k in ['soft', 'light', 'shade', 'white', 'matte', 'crisp']) {
        final o = await draw([
          Touch(k, .05, 100, const [.25, .25, .3, .25]),
        ]);
        var near = 0;
        for (var y = 95; y < 106; y++) {
          for (var x = 100; x < 120; x++) {
            near = near > off(o, x, y) ? near : off(o, x, y);
          }
        }
        expect(near, greaterThan(1), reason: k); // 그대로인 곳의 오차는 1까지
        expect(off(o, 100, 200), lessThanOrEqualTo(1), reason: k);
        expect(off(o, 300, 100), lessThanOrEqualTo(1), reason: k);
      }
      final light = await draw([
        Touch('light', .05, 100, const [.25, .25]),
      ]);
      expect(at(light, 100, 100), greaterThan(px[(100 * n + 100) * 4 + 1] + 15));
      final erased = await draw([
        Touch('light', .05, 100, const [.25, .25]),
        for (var i = 0; i < 3; i++) Touch('erase', .15, 100, const [.25, .25]),
      ]);
      expect(off(erased, 100, 100), lessThanOrEqualTo(2));

      // 이어 그린 결과와 처음부터 다시 그린 결과가 같다
      final live = Edits(),
          whole = [
            push,
            Touch('shade', .06, 70, const [.5, .5, .55, .5, .6, .55]),
            Touch('push', .08, 80, const [.5, .5, .5, .53, .5, .56]),
          ];
      for (final t in whole) {
        final k = touchKey(live.touches.keys);
        for (var i = 1; i <= t.length; i++) {
          live.set(k, Touch(t.tool, t.size, t.strength, t.at.sublist(0, i * 2)).toJson());
          fx.touch.update(live.touches);
        }
      }
      final grown = await renderFull(r, src, live, fx: fx), again = await Retouch.build(src, const []);
      expect(maxDiff(grown.rgba, (await renderFull(r, src, live, fx: again)).rgba), lessThanOrEqualTo(2));
      expect(maxDiff((await draw(const [])).rgba, px), lessThanOrEqualTo(1));
    });
  });

  test('원본 위의 점이 회전·뒤집기 뒤 어디로 가는지', () {
    const src = ui.Size(300, 200);
    void near(ui.Offset a, ui.Offset b) => expect((a - b).distance, lessThan(1e-9), reason: '$a $b');
    near(const Geo().place(const ui.Offset(.2, .3), src), const ui.Offset(.2, .3));
    near(const Geo().turned().place(const ui.Offset(.2, .3), src), const ui.Offset(.7, .2));
    near(const Geo().flipped().place(const ui.Offset(.2, .3), src), const ui.Offset(.8, .3));
    for (final g in [const Geo(angle: 12), const Geo(angle: -7).turned(), const Geo(angle: 5).turned().turned().flipped(), const Geo(fv: true).turned()]) {
      near(g.find(g.place(const ui.Offset(.2, .3), src), src), const ui.Offset(.2, .3));
    }
  });

  test('JPG에 촬영 정보가 남고 방향은 초기화된다', () async {
    final o = img.Image(width: 20, height: 10);
    o.exif.imageIfd['Make'] = 'TestCam';
    o.exif.imageIfd.orientation = 6;
    final src = img.encodeJpg(o);
    final out = img.decodeJpg(await encode(Rendered(Uint8List(10 * 20 * 4)..fillRange(0, 800, 255), 10, 20), png: false, original: src))!;
    expect((out.width, out.height), (10, 20));
    expect(out.exif.imageIfd['Make'].toString(), contains('TestCam'));
    expect(out.exif.imageIfd.orientation ?? 1, 1);
  });
}
