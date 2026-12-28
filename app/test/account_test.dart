import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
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

  test('카카오로 로그인하면 새 폰에서도 같은 아이디로 들어간다', () async {
    const port = 48733;
    final server = Uri.parse('http://127.0.0.1:$port');
    final fake = await Process.start('node', ['../server/fake/run.js'], environment: {'PORT': '$port'});
    addTearDown(() async {
      fake.kill();
      await fake.exitCode;
    });
    await fake.stdout.transform(utf8.decoder).first;
    // 브라우저가 하는 일: 로그인 화면을 열고 '동의하고 계속하기'를 눌러 돌아온다
    var close = false;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('pairtone/login');
    messenger.setMockMethodCallHandler(channel, (c) async {
      if (close) return null;
      final res = await (await HttpClient().getUrl(Uri.parse(c.arguments as String))).close();
      return RegExp(r'href="(pairtone://login[^"]+)"').firstMatch(await utf8.decodeStream(res))![1];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final a = Account(), b = Account(), c = Account();
    final t = await a.login(server, 'kakao');
    expect((t!.name, a.token), ('지우', null));
    await a.signUp(server, 'jiwoo.log', '지우', ticket: t);
    await until(() => a.online);
    expect(a.logins, ['kakao']);

    expect(await b.login(server, 'kakao'), null);
    expect(
      [b.id, b.name, b.logins],
      [
        'jiwoo.log',
        '지우',
        ['kakao'],
      ],
    );
    await until(() => b.online);
    expect(a.online && a.token != b.token, true, reason: '예전 폰도 그대로 쓴다');
    await b.login(server, 'google');
    expect(b.logins, ['kakao', 'google']);
    await until(() => a.logins.length == 2);

    await c.signUp(server, 'haneul_', '하늘');
    await expectLater(c.login(server, 'kakao'), throwsA(isA<ServerException>().having((e) => e.message, '말', contains('이미'))));
    expect((c.id, c.logins.length), ('haneul_', 0));
    close = true;
    await expectLater(c.login(server, 'google'), throwsA(isA<ServerException>().having((e) => e.message, '말', contains('취소'))));
    for (final x in [a, b, c]) {
      x.dispose();
    }
  }, timeout: const Timeout(Duration(seconds: 40)));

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
