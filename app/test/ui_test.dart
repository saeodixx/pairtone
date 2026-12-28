import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_together/account.dart';
import 'package:photo_together/album.dart';
import 'package:photo_together/editor.dart';
import 'package:photo_together/friends.dart';
import 'package:photo_together/home.dart';
import 'package:photo_together/login.dart';
import 'package:photo_together/main.dart';
import 'package:photo_together/react.dart';
import 'package:photo_together/render.dart';
import 'package:photo_together/retouch.dart';
import 'package:photo_together/room.dart';
import 'package:photo_together/saved.dart';
import 'package:photo_together/setup.dart';
import 'package:photo_together/ui.dart';

import 'face.dart';

Friend person(String id, String name, {bool online = false, String? room}) => Friend({'id': id, 'name': name, 'online': online, 'seen': 0, 'room': room});

/// 사진과 얼굴이 준비된 방
Future<Room> photoRoom() async {
  await Renderer.load();
  final room = Room(Uri.parse('http://127.0.0.1:9'), 'abcd2345', '지우');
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
  return room;
}

final haneul = Person({'id': 'p', 'name': '하늘', 'user': 'haneul_'});

void tell(Room room, News kind) {
  room
    ..me = Person({'id': 'me', 'name': '지우'})
    ..online = true;
  kind == News.left ? room.people.remove('p') : room.people['p'] = haneul;
  room.news.value = (kind: kind, who: haneul);
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  room.notifyListeners();
}

void main() {
  testWidgets('서버가 자고 있어 오래 걸리면 기다리라고 알리고, 끝나면 치운다', (t) async {
    late BuildContext at;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              at = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    const text = '쉬던 서버를 깨우는 중이에요. 1분쯤 걸려요.';
    final quick = Completer<int>(), a = waking(at, quick.future);
    await t.pump(const Duration(seconds: 1));
    quick.complete(1);
    expect(await a, 1);
    await t.pump(const Duration(seconds: 10));
    expect(find.text(text), findsNothing, reason: '금방 끝나면 알리지 않는다');

    final slow = Completer<int>(), b = waking(at, slow.future);
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 50));
    expect(find.text(text), findsOneWidget);
    slow.completeError('x');
    await expectLater(b, throwsA('x'));
    await t.pumpAndSettle();
    expect(find.text(text), findsNothing);
  });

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

    testWidgets('로그인을 고르거나, 로그인 없이 시작하거나, 프로필에서 연결한다: $label', (t) async {
      final before = loginWith;
      loginWith = ['kakao', 'google'];
      addTearDown(() => loginWith = before);
      Future<void> tap(String text) async {
        await t.scrollUntilVisible(find.text(text), 80, scrollable: find.byType(Scrollable).first);
        await t.pump();
        await t.tap(find.text(text));
        await t.pumpAndSettle();
      }

      await show(t, Setup(Account()));
      expect(find.text('카카오 로그인'), findsOneWidget);
      expect(find.text('Google로 계속하기'), findsOneWidget);
      expect(find.byKey(const Key('id')), findsNothing);
      for (final b in t.widgetList(find.byType(LoginButton))) {
        expect(t.getSize(find.byWidget(b)).height, greaterThanOrEqualTo(48));
      }
      await tap('카카오 로그인');
      expect(find.textContaining('서버 주소를 적어'), findsOneWidget);
      await tap('로그인 없이 시작하기');
      expect(find.byKey(const Key('id')), findsOneWidget);
      expect(find.textContaining('서버 주소를 적어'), findsNothing);
      await t.binding.handlePopRoute(); // 뒤로 가면 앱이 꺼지지 않고 고르는 화면으로
      await t.pumpAndSettle();
      expect(find.byKey(const Key('id')), findsNothing);

      final me = full()..logins = ['kakao'];
      await show(t, Scaffold(body: SingleChildScrollView(child: LinkLogin(me))));
      expect(find.text('카카오 로그인'), findsNothing);
      expect(find.textContaining('카카오 로그인을 연결했어요'), findsOneWidget);
      expect(find.text('Google로 계속하기'), findsOneWidget);
    });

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
        room = await photoRoom();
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

    testWidgets('친구가 들어오면 얼굴 보정만, 나가면 다시 전부: $label', (t) async {
      late Room room;
      await t.runAsync(() async => room = await photoRoom());
      await show(t, Editor(room, full()));
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.text('자르기'));
      await t.pump();
      tell(room, News.came);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('하늘이 들어왔어요'), findsOneWidget);
      for (final x in ['AI', '보정', '필터', '자르기']) {
        expect(find.text(x), findsNothing, reason: x);
      }
      for (final x in ['피부', '얼굴', '터치']) {
        expect(find.text(x), findsOneWidget, reason: x);
      }
      expect(find.byKey(const Key('crop')), findsNothing);
      expect(t.takeException(), isNull);
      tell(room, News.left);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('하늘이 나갔어요'), findsOneWidget);
      expect(find.text('자르기'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      expect(find.text('하늘이 나갔어요'), findsNothing);
      await t.pumpWidget(const SizedBox());
      room.dispose();
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('이모지는 서랍에서 골라 누른 자리에 보낸다: $label', (t) async {
      late Room room;
      await t.runAsync(() async => room = await photoRoom());
      await show(t, Editor(room, full()));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.bySemanticsLabel('이모지 꺼내기'), findsNothing); // 혼자면 보낼 사람이 없다
      tell(room, News.came);
      await t.pump(const Duration(seconds: 6));
      await t.tap(find.text('터치'));
      await t.pump();
      expect(find.text('밀면 이모지가 나와요'), findsOneWidget);
      await t.tap(find.byKey(const Key('react-handle')));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('react-😱')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('과한 곳을 톡 눌러요'), findsOneWidget);
      await t.tapAt(t.getCenter(find.byType(InteractiveViewer)));
      await t.pump(const Duration(milliseconds: 400));
      final r = room.reactions.value.single;
      expect(r.emoji, '😱');
      expect((r.at - const Offset(.5, .5)).distance, lessThan(.02));
      expect(find.byType(ReactMark), findsOneWidget);
      expect((t.getCenter(find.byType(ReactMark)) - t.getCenter(find.byType(InteractiveViewer))).distance, lessThan(1));
      expect(room.edits.touches, isEmpty); // 붓이 같이 그어지면 안 된다
      expect(t.takeException(), isNull);
      await t.tap(find.bySemanticsLabel('이모지 넣어 두기'));
      await t.pump(const Duration(seconds: 3));
      expect(find.byKey(const Key('react-handle')), findsOneWidget);
      expect(find.byType(ReactMark), findsNothing);
      // 밀어서 꺼내고, 이 방에서만 끈다
      await t.drag(find.byKey(const Key('react-handle')), const Offset(-60, 0));
      await t.pump(const Duration(milliseconds: 300));
      await t.ensureVisible(find.bySemanticsLabel('이모지 반응 설정'));
      await t.pump();
      await t.tap(find.bySemanticsLabel('이모지 반응 설정'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.text('이 방에서만 끄기'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(room.hear, isFalse);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      room.dispose();
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('이모지 손잡이 자리는 뒤로 가기에서 뺀다: $label', (t) async {
      final sent = <Object?>[];
      const edge = MethodChannel('pairtone/edge');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(edge, (c) async => sent.add(c.arguments));
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(edge, null));
      late Room room;
      await t.runAsync(() async => room = await photoRoom());
      await show(t, Editor(room, full()));
      await t.pump(const Duration(milliseconds: 100));
      expect(sent, isEmpty); // 혼자면 손잡이가 없다
      tell(room, News.came);
      await t.pump(const Duration(seconds: 6));
      final at = (sent.last as List).cast<int>();
      final handle = t.getRect(find.byKey(const Key('react-handle')));
      expect(at[0], lessThanOrEqualTo(handle.left.round()));
      expect(at[1], lessThan(handle.top));
      expect(at[2], size.width);
      expect(at[3], greaterThan(handle.bottom));
      expect(at[3] - at[1], lessThanOrEqualTo(200)); // 안드로이드는 한쪽 끝에서 200dp 까지만 빼 준다
      await t.tap(find.byKey(const Key('react-handle')));
      await t.pump(const Duration(milliseconds: 300));
      expect(sent.last, isNull); // 꺼낸 뒤에는 돌려준다
      await t.pumpWidget(const SizedBox());
      room.dispose();
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('보정 기록, 부르기 안내와 기다리는 카드: $label', (t) async {
      late Room room;
      await t.runAsync(() async => room = await photoRoom());
      final a = full();
      await show(t, Editor(room, a));
      room.set({'slim': 10});
      room.set({'slim': 40, 'exposure': 5});
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.bySemanticsLabel('보정 기록'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('보정 2가지'), findsOneWidget);
      await t.tap(find.text('+10').evaluate().isEmpty ? find.text('10') : find.text('+10'));
      await t.pump();
      expect(find.textContaining('보정 1개가 사라져요'), findsOneWidget);
      await t.tap(find.text('이때로 되돌리기'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect((room.edits.values['slim'], room.edits.values['exposure']), (10, 0));
      await t.tap(find.bySemanticsLabel('친구 부르기'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('친구를 부를까요?'), findsOneWidget);
      await t.tap(find.text('친구 부르기'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('부르기').first);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('하늘을 불렀어요'), findsOneWidget);
      expect(t.takeException(), isNull);
      tell(room, News.came);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('하늘을 불렀어요'), findsNothing);
      await t.pumpWidget(const SizedBox());
      room.dispose();
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('모아 보기·사진·친구·저장 화면이 넘치지 않는다: $label', (t) async {
      final a = full();
      await show(t, Album(a));
      expect(find.text('곧 사라짐'), findsNothing); // 가장 오래된 것도 4일 남았다
      expect(find.byType(RecentTile), findsNWidgets(4));
      a.recents.add(Recent('http://127.0.0.1:9', 'zzzz2345', DateTime.now().subtract(const Duration(days: 6, hours: 12)), [(name: '수빈', pic: null)]));
      await show(t, Album(a, key: UniqueKey()));
      await t.tap(find.text('곧 사라짐'));
      await t.pump();
      expect(find.byType(RecentTile), findsOneWidget);
      await show(t, Album(Account()));
      expect(find.textContaining('아직 보정한 사진이 없어요'), findsOneWidget);
      await show(t, PhotoPage(a, a.recents.first));
      expect(find.text('하늘과 보정한 사진'), findsOneWidget);
      await show(t, FriendPage(a, a.friends.last));
      expect(find.text('아직 같이 보정한 사진이 없어요.'), findsOneWidget);
      await show(t, FriendPage(a, a.friends.first, key: UniqueKey()));
      expect(find.byType(RecentTile), findsWidgets);
      final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
      await show(t, Saved(bytes: png, name: 'p', size: const Size(3024, 4032)));
      expect(find.textContaining('3024 × 4032, PNG'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
