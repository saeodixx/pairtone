import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_together/account.dart';
import 'package:photo_together/editor.dart';
import 'package:photo_together/friends.dart';
import 'package:photo_together/home.dart';
import 'package:photo_together/main.dart';
import 'package:photo_together/render.dart';
import 'package:photo_together/retouch.dart';
import 'package:photo_together/room.dart';
import 'package:photo_together/setup.dart';

import 'face.dart';

Friend person(String id, String name, {bool online = false, String? room}) => Friend({'id': id, 'name': name, 'online': online, 'seen': 0, 'room': room});

void main() {
  // 아주 작은 화면, 보통 화면, 큰 글씨
  for (final (size, scale) in [(const Size(320, 568), 1.0), (const Size(360, 640), 1.3), (const Size(412, 915), 1.0), (const Size(834, 1112), 1.0)]) {
    final label = '${size.width.toInt()}x${size.height.toInt()} 글씨 $scale';
    Future<void> show(WidgetTester t, Widget w) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: appTheme,
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!,
          ),
          home: w,
        ),
      );
      await t.pump();
    }

    Account full() => Account()
      ..server = Uri.parse('http://127.0.0.1:9')
      ..id = 'jiwoo.log'
      ..name = '지우'
      ..online = true
      ..friends = [person('haneul_', '하늘', online: true), person('a.very.long.id.name', '이름이아주아주긴친구입니다')]
      ..requests = [person('subin.zip', '수빈')]
      ..calls = [person('haneul_', '하늘', room: 'abcd2345')]
      ..recents = [
        for (var i = 0; i < 4; i++) Recent('http://127.0.0.1:9', 'abcd234$i', DateTime.now().subtract(Duration(days: i)), [(name: '하늘', pic: null)]),
      ];

    testWidgets('시작·홈·친구 화면이 넘치지 않는다: $label', (t) async {
      final a = full();
      await show(t, Setup(Account()));
      await show(t, Home(a..recents = []));
      expect(find.text('하늘이 불러요'), findsOneWidget);
      await show(t, Home(full()));
      expect(find.text('하늘과 보정 중'), findsOneWidget);
      // 사진은 가려진 채로 시작한다
      expect(find.bySemanticsLabel('사진 보이기'), findsOneWidget);
      await show(t, Friends(full()));
      expect(find.text('내 친구 2'), findsOneWidget);
    });

    testWidgets('보정 화면의 모든 탭이 넘치지 않는다: $label', (t) async {
      late Room room;
      await t.runAsync(() async {
        await Renderer.load();
        room = Room(Uri.parse('http://127.0.0.1:9'), 'abcd2345', '지우');
        final d = ui.ImageDescriptor.raw(
          await ui.ImmutableBuffer.fromUint8List(Uint8List(200 * 200 * 4)..fillRange(0, 160000, 200)),
          width: 200,
          height: 200,
          pixelFormat: ui.PixelFormat.rgba8888,
        );
        room
          ..photo = {'id': 'x', 'name': 'p.jpg'}
          ..image = (await (await d.instantiateCodec()).getNextFrame()).image;
        room
          ..fx = await Retouch.build(room.image!, fakeFace())
          ..faceState = FaceState.found;
      });
      await show(t, Editor(room, full()));
      await t.pump(const Duration(milliseconds: 100));
      for (final tab in ['AI', '피부', '얼굴', '터치', '필터', '자르기', '보정']) {
        await t.tap(find.text(tab).last);
        await t.pump(const Duration(milliseconds: 200));
        expect(t.takeException(), isNull, reason: tab);
      }
      await t.tap(find.text('얼굴'));
      await t.pump();
      for (final g in ['눈', '눈썹', '코', '입', '메이크업']) {
        await t.tap(find.text(g).first, warnIfMissed: false);
        await t.pump(const Duration(milliseconds: 200));
      }
      // 터치: 한 손가락은 긋기, 두 손가락은 긋지 않고 확대, 콕 누르면 잡티 지우기
      await t.tap(find.text('터치'));
      await t.pump();
      final mid = t.getCenter(find.byType(InteractiveViewer));
      await t.dragFrom(mid, const Offset(40, 0));
      await t.pump(const Duration(milliseconds: 100));
      expect(room.edits.touches.values.single.tool, 'push');
      final f1 = await t.startGesture(mid, pointer: 7);
      await f1.moveBy(const Offset(12, 0));
      await f1.moveBy(const Offset(12, 0));
      final f2 = await t.startGesture(mid + const Offset(30, 30), pointer: 8);
      await f2.moveBy(const Offset(20, 20));
      await f1.up();
      await f2.up();
      await t.pump(const Duration(milliseconds: 100));
      expect(room.edits.touches.length, 1);
      await t.tap(find.byKey(const Key('tool-touch-heal')));
      await t.pump();
      await t.tapAt(mid);
      await t.pump(const Duration(milliseconds: 100));
      expect(room.edits.touches.values.last.tool, 'heal');
      expect(t.takeException(), isNull);
      await t.tap(find.text('초기화'));
      await t.pump(const Duration(milliseconds: 100));
      expect(room.edits.touches, isEmpty);
      room.undo();
      expect(room.edits.touches.length, 2);
      await t.tap(find.text('AI'));
      await t.pump();
      await t.tap(find.byKey(const Key('tool-ai-all')));
      await t.pump(const Duration(milliseconds: 200));
      expect(room.edits.ai, 'all');
      expect(find.byKey(const Key('split')), findsOneWidget);
      await t.tap(find.text('저장'));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('저장하기'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      room.dispose();
      await t.pump(const Duration(seconds: 5));
    });
  }
}
