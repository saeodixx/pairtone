import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_together/account.dart';
import 'package:photo_together/room.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> until(bool Function() ok) async {
  final end = DateTime.now().add(const Duration(seconds: 8));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('시간 초과');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test('남은 날짜 말', () {
    final n = DateTime.now(), noon = DateTime(n.year, n.month, n.day, 12);
    DateTime day(int d) => DateTime(noon.year, noon.month, noon.day + d, 12);
    expect(
      [
        for (final d in [-1, 0, 1, 2, 7]) vanishes(day(d)),
      ],
      ['곧 사라져요', '오늘 사라져요', '내일 사라져요', '2일 뒤 사라져요', '7일 뒤 사라져요'],
    );
  });

  const port = 48732;
  final server = Uri.parse('http://127.0.0.1:$port');
  final data = Directory.systemTemp.createTempSync('pt-acc');
  late Process node;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    node = await Process.start('node', ['../server/server.js', '--local'], environment: {'PORT': '$port', 'DATA_DIR': data.path});
    await node.stdout.transform(utf8.decoder).first;
  });
  tearDownAll(() async {
    node.kill();
    await node.exitCode;
    data.deleteSync(recursive: true);
  });

  test('등록, 친구 요청, 부르기, 방에서 친구로 보이기', () async {
    final a = Account(), b = Account();
    await a.load();
    await b.load();
    await a.signUp(server, 'jiwoo.log', '지우');
    await expectLater(b.signUp(server, 'jiwoo.log', '남'), throwsA(isA<ServerException>()));
    await b.signUp(server, 'haneul_', '하늘');
    await until(() => a.online && b.online);
    final heard = <String>[];
    a.said.stream.listen(heard.add);
    a.add('haneul_');
    await until(() => b.requests.length == 1 && heard.length == 1);
    b.accept('jiwoo.log');
    await until(() => a.friends.length == 1 && a.friends.first.online);
    final code = await createRoom(server);
    a.call('haneul_', code);
    await until(() => b.calls.length == 1);
    expect(b.calls.first.room, code);
    b.answered(code);
    await until(() => b.calls.isEmpty);

    final ra = Room(server, code, a.name, token: a.token), rb = Room(server, code, b.name, token: b.token);
    await until(() => ra.people.length == 1 && rb.people.length == 1);
    expect(ra.people.values.first.user, 'haneul_');
    ra.dispose();
    rb.dispose();

    b.disconnect();
    await until(() => !a.friends.first.online);
    await a.remember(Recent('$server', code, DateTime.now(), [(name: '하늘', pic: null)]), null);
    expect(a.recents.single.code, code);

    // 남은 날짜는 서버를 따르고, 기간이 지나 없어진 사진만 기록에서 빠진다
    final now = DateTime.now(), kept = await createRoom(server);
    final up =
        await (await HttpClient().postUrl(server.resolve('/api/rooms/$kept/photo'))
              ..add(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')))
            .close();
    expect(up.statusCode, 200);
    final past = now.subtract(const Duration(days: 9));
    await a.remember(Recent('$server', 'gone2345', past, const []), null);
    await a.remember(Recent('$server', kept, past, const []), null);
    await a.remember(Recent('http://127.0.0.1:9', 'away2345', past, const []), null);
    await a.checkRecents();
    expect([for (final r in a.recents) r.code], ['away2345', kept, code]);
    expect(daysLeft(a.recents[1].until), 7);
    expect(Recent.fromJson(jsonDecode(jsonEncode(a.recents[1])) as Map).until.difference(a.recents[1].until).inSeconds, 0);
    a.dispose();
    b.dispose();
  }, timeout: const Timeout(Duration(seconds: 40)));
}
