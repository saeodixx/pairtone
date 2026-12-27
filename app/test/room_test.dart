import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_together/edits.dart';
import 'package:photo_together/room.dart';
import 'package:photo_together/touch.dart';

import 'face.dart';

// 진짜 서버(node)를 띄워 두 사람이 접속한 상황을 확인한다.
Future<void> until(bool Function() ok) async {
  final end = DateTime.now().add(const Duration(seconds: 8));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('시간 초과');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  const port = 48731;
  final server = Uri.parse('http://127.0.0.1:$port');
  final data = Directory.systemTemp.createTempSync('pt-room');
  late Process node;
  Future<void> start() async {
    node = await Process.start('node', ['../server/server.js', '--local'], environment: {'PORT': '$port', 'DATA_DIR': data.path});
    await node.stdout.transform(utf8.decoder).first;
  }

  setUpAll(start);
  tearDownAll(() async {
    node.kill();
    await node.exitCode;
    data.deleteSync(recursive: true);
  });

  test('사진 공유, 동시 수정, 되돌리기, 재접속', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    final code = await createRoom(server);
    final a = Room(server, code, '가', finder: (_) async => fakeFace()), b = Room(server, code, '나');
    await until(() => a.online && b.online && a.people.length == 1 && b.people.length == 1);

    final png = img.encodePng(img.Image(width: 64, height: 48)..clear(img.ColorRgb8(90, 120, 200)));
    await a.upload(png, '바다 사진.png');
    await until(() => a.image != null && b.image != null);
    expect(b.original, png);
    // 한 사람이 찾은 얼굴을 둘이 같이 쓴다
    await until(() => a.faceState == FaceState.found && b.faceState == FaceState.found);
    expect(b.fx!.face!.raw.length, 266);
    expect(b.people.values.single.color, friendColors.first);
    expect(b.fileName, '바다 사진');
    expect(a.progress, null);
    await expectLater(a.upload(utf8.encode('사진 아님'), 'x.png'), throwsA(isA<ServerException>()));

    b.set({'slim': 25, 'ai': 'skin', 'smooth': 40});
    await until(() => a.edits.values['slim'] == 25 && a.edits.ai == 'skin' && a.edits.values['smooth'] == 40);
    a.set({'exposure': 30});
    b.set({'contrast': 12});
    await until(() => a.edits.values['contrast'] == 12 && b.edits.values['exposure'] == 30);

    // 같은 항목을 동시에 바꿔도 두 화면이 같은 값으로 끝난다
    for (var i = 0; i < 40; i++) {
      a.change({'temp': i});
      b.change({'temp': -i});
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    a.commit();
    b.commit();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(a.edits.values['temp'], b.edits.values['temp']);

    // 되돌리기는 내 수정만
    a.set({'geo': const Geo().turned().toJson()});
    await until(() => b.edits.geo.rot == 1);
    a.undo();
    await until(() => b.edits.geo.rot == 0);
    expect(b.edits.values['contrast'], 12);
    a.redo();
    await until(() => b.edits.geo.rot == 1);

    // 동시에 그은 획은 둘 다 남고, 되돌리기는 내 획만 지운다
    final ka = touchKey(const []), kb = touchKey(const []);
    for (var i = 1; i <= 20; i++) {
      final at = [
        for (var n = 0; n < i; n++) ...[n / 20, .5],
      ];
      a.change({ka: Touch('push', .1, 60, at).toJson()});
      b.change({kb: Touch('light', .05, 40, at).toJson()});
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    a.commit();
    b.commit();
    bool both(Room r) => r.edits.touches[ka]?.length == 20 && r.edits.touches[kb]?.length == 20;
    await until(() => both(a) && both(b));
    expect(a.edits.touches.keys.toList(), b.edits.touches.keys.toList());
    a.undo();
    await until(() => !b.edits.touches.containsKey(ka));
    expect(a.edits.touches.keys, [kb]);
    // 긴 획 40개도 나눠 보내져 연결이 끊기지 않는다
    final many = <String, Object>{};
    for (var i = 0; i < 40; i++) {
      many[touchKey([...a.edits.touches.keys, ...many.keys])] = Touch('soft', .05, 50, [for (var n = 0; n < 128; n++) .1234]).toJson();
    }
    a.set(many);
    await until(() => b.edits.touches.length == 41);
    a.undo();
    await until(() => b.edits.touches.length == 1);

    // 서버가 꺼졌다 켜져도 보정이 남고, 끊긴 동안 바꾼 것도 전달된다
    // (서버는 0.4초마다 저장하므로, 저장된 뒤에 강제로 끈다)
    await Future<void>.delayed(const Duration(milliseconds: 600));
    node.kill();
    await node.exitCode;
    await until(() => !a.online && !b.online);
    a.set({'fade': 44});
    await start();
    await until(() => a.online && b.online && b.edits.values['fade'] == 44);
    expect(b.edits.values['exposure'], 30);
    expect(b.edits.touches[kb]!.length, 20);
    expect(b.image, isNotNull);

    b.dispose();
    await until(() => a.people.isEmpty);
    a.dispose();
  }, timeout: const Timeout(Duration(seconds: 50)));
}
