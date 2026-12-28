import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'room.dart';

class Friend {
  Friend(Map j)
    : id = j['id'] as String,
      name = j['name'] as String,
      pic = j['pic'] as String?,
      online = j['online'] == true,
      seen = j['seen'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['seen'] as int),
      room = j['room'] as String?;
  final String id, name;
  final String? pic, room; // room은 나를 부른 방
  final bool online;
  final DateTime? seen;
}

/// 같이 보정한 사진 한 장의 기록. 이 기기에만 남는다.
class Recent {
  Recent(this.server, this.code, this.at, this.people, [DateTime? until, this.ids = const []]) : until = until ?? at.add(keep);
  Recent.fromJson(Map j)
    : server = j['server'] as String,
      code = j['code'] as String,
      at = DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      until = DateTime.fromMillisecondsSinceEpoch(j['until'] as int? ?? (j['at'] as int) + keep.inMilliseconds),
      people = [for (final p in j['people'] as List) (name: p['name'] as String, pic: p['pic'] as String?)],
      ids = [...?(j['ids'] as List?)?.cast<String>()];
  final String server, code;
  final DateTime at;

  /// 서버가 아무도 안 연 사진을 맡아 두는 기간
  static const keep = Duration(days: 7);

  /// 사진이 서버에서 지워지는 때. 친구가 열면 늦춰지므로 서버에 물어 고친다.
  DateTime until;
  final List<({String name, String? pic})> people;

  /// 같이한 친구들의 아이디. 예전 기록에는 없다.
  final List<String> ids;
  bool withFriend(Friend f) => ids.isEmpty ? people.any((p) => p.name == f.name) : ids.contains(f.id);
  Map toJson() => {
    'server': server,
    'code': code,
    'at': at.millisecondsSinceEpoch,
    'until': until.millisecondsSinceEpoch,
    'people': [
      for (final p in people) {'name': p.name, 'pic': p.pic},
    ],
    'ids': ids,
  };
}

/// 카카오나 구글로 확인했지만 아직 아이디가 없는 사람. 아이디를 정할 때 flow를 같이 낸다.
typedef Ticket = ({String flow, String name});

/// 내 아이디와 친구 목록. 서버와 계속 이어져 있어 친구 요청과 부르기가 바로 온다.
class Account extends ChangeNotifier {
  SharedPreferences? _prefs;
  Directory? _dir;
  bool loaded = false, online = false;
  Uri? server;
  String? token;
  String id = '', name = '';
  String? pic;

  /// 이 아이디에 연결한 로그인 (kakao, google)
  List<String> logins = const [];
  List<Friend> friends = const [], requests = const [], calls = const [];
  List<Recent> recents = [];

  /// 홈에서 사진을 또렷하게 보일지. 옆 사람이 볼 수 있어 처음에는 가린다.
  bool showPhotos = false;

  /// 친구가 보낸 이모지를 볼지, 받을 때 울릴지, 꺼내는 법을 이미 아는지
  bool hearReacts = true, buzzReacts = false, knowsReacts = false;

  /// 서버가 알려 주는 한마디 ("요청을 보냈어요" 같은 것)
  final said = StreamController<String>.broadcast();

  WebSocket? _ws;
  Timer? _retry;
  bool _want = true, _closed = false;
  int _try = 0;

  Future<void> load() async {
    final p = _prefs = await SharedPreferences.getInstance();
    try {
      _dir = await getApplicationSupportDirectory();
    } catch (_) {} // 테스트에서는 없다
    server = Uri.tryParse(p.getString('server') ?? '');
    token = p.getString('token');
    id = p.getString('id') ?? '';
    name = p.getString('name') ?? '';
    pic = p.getString('pic');
    logins = p.getStringList('logins') ?? const [];
    showPhotos = p.getBool('showPhotos') ?? false;
    hearReacts = p.getBool('hearReacts') ?? true;
    buzzReacts = p.getBool('buzzReacts') ?? false;
    knowsReacts = p.getBool('knowsReacts') ?? false;
    try {
      recents = [for (final r in jsonDecode(p.getString('recents') ?? '[]') as List) Recent.fromJson(r as Map)];
    } catch (_) {
      recents = [];
    }
    loaded = true;
    if (_closed) return;
    notifyListeners();
    connect();
  }

  void togglePhotos() {
    showPhotos = !showPhotos;
    _prefs?.setBool('showPhotos', showPhotos);
    notifyListeners();
  }

  void setReacts({bool? hear, bool? buzz, bool? knows}) {
    hearReacts = hear ?? hearReacts;
    buzzReacts = buzz ?? buzzReacts;
    knowsReacts = knows ?? knowsReacts;
    _prefs
      ?..setBool('hearReacts', hearReacts)
      ..setBool('buzzReacts', buzzReacts)
      ..setBool('knowsReacts', knowsReacts);
    notifyListeners();
  }

  Uri picUrl(String pic, [Uri? from]) => (from ?? server!).resolve('/api/pic/$pic');

  Future<void> signUp(Uri at, String newId, String newName, {Ticket? ticket}) async {
    final m = await _post(at.resolve('/api/people'), utf8.encode(jsonEncode({'id': newId, 'name': newName, 'login': ?ticket?.flow})));
    await _enter(at, m['token'] as String, newId.trim().toLowerCase(), newName.trim());
  }

  Future<void> _enter(Uri at, String newToken, String newId, String newName, [String? newPic, List<String> newLogins = const []]) async {
    server = at;
    token = newToken;
    id = newId;
    name = newName;
    pic = newPic;
    logins = newLogins;
    await _keep();
    notifyListeners();
    connect();
  }

  static const _browser = MethodChannel('pairtone/login');

  /// 브라우저에서 카카오나 구글로 로그인한다. 등록한 기기면 내 아이디에 연결하고, 쓰던 사람이면 그 아이디로 들어간다.
  /// 처음 온 사람이면 아이디를 정할 때 쓸 [Ticket]을 준다. [wait]는 서버를 기다리는 동안 알릴 때 쓴다.
  Future<Ticket?> login(Uri at, String via, {Future<Map> Function(Future<Map>)? wait}) async {
    Future<Map> ask(String path, Map body, [String? mine]) {
      final f = _post(at.resolve(path), utf8.encode(jsonEncode(body)), token: mine);
      return wait == null ? f : wait(f);
    }

    final mine = token, start = await ask('/api/login/start', {'via': via});
    final String? back;
    try {
      back = await _browser.invokeMethod<String>('open', start['url']);
    } catch (_) {
      throw ServerException('브라우저를 열지 못했어요. 브라우저 앱이 있는지 확인해 주세요.');
    }
    if (back == null) throw ServerException('로그인을 취소했어요.');
    final code = Uri.tryParse(back)?.queryParameters['code'];
    if (code == null) throw ServerException('로그인을 마치지 못했어요. 다시 로그인해 주세요.');
    final m = await ask('/api/login', {'flow': start['flow'], 'code': code}, mine);
    if (_closed) return null;
    final id = m['id'] as String?;
    if (id == null) return (flow: start['flow'] as String, name: m['name'] as String);
    final vias = [...(m['logins'] as List).cast<String>()];
    if (m['token'] case final String t) {
      await _enter(at, t, id, m['name'] as String, m['pic'] as String?, vias);
    } else {
      logins = vias;
      await _keep();
      notifyListeners();
    }
    return null;
  }

  Future<void> _keep() async {
    final p = _prefs;
    if (p == null) return;
    Future<void> put(String k, String? v) => v == null ? p.remove(k) : p.setString(k, v);
    await put('server', server?.toString());
    await put('token', token);
    await put('id', id);
    await put('name', name);
    await put('pic', pic);
    await p.setStringList('logins', logins);
  }

  /// 이 기기에서 로그아웃. 다른 서버로 옮길 때 쓴다.
  Future<void> leave() async {
    token = null;
    logins = const [];
    friends = requests = calls = const [];
    disconnect();
    await _keep();
    notifyListeners();
  }

  static Future<Map> _post(Uri url, List<int> body, {String? token}) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await http.postUrl(url);
      req.contentLength = body.length;
      if (token != null) req.headers.set('authorization', 'Bearer $token');
      req.add(body);
      final res = await req.close().timeout(wakeLimit);
      final m = jsonDecode(await utf8.decodeStream(res)) as Map;
      if (res.statusCode != 200) throw ServerException(m['error'] as String? ?? '서버가 응답하지 않아요.');
      return m;
    } on ServerException {
      rethrow;
    } catch (_) {
      throw ServerException('서버에 연결할 수 없어요. 주소가 맞는지, 서버가 켜져 있는지 확인해 주세요.');
    } finally {
      http.close(force: true);
    }
  }

  Future<void> setPic(Uint8List jpg) async {
    pic = (await _post(server!.resolve('/api/pic'), jpg, token: token))['pic'] as String;
    await _keep();
    notifyListeners();
  }

  void connect() {
    _want = true;
    if (_ws == null && _retry == null && token != null && !_closed) _open(++_try);
  }

  void disconnect() {
    _want = false;
    _try++;
    _retry?.cancel();
    _retry = null;
    _ws?.close();
    _ws = null;
    online = false;
  }

  Future<void> _open(int turn) async {
    WebSocket? ws;
    try {
      ws = await WebSocket.connect(server!.replace(scheme: server!.scheme == 'https' ? 'wss' : 'ws', path: '/ws').toString())
          .timeout(const Duration(seconds: 8));
      if (turn != _try || _closed) {
        await ws.close();
        return;
      }
      _ws = ws..pingInterval = const Duration(seconds: 15);
      ws.add(jsonEncode({'t': 'hello', 'token': token}));
      await for (final d in ws) {
        _onMessage(jsonDecode(d as String) as Map);
      }
    } catch (_) {}
    if (turn != _try || _closed || !_want || token == null) return;
    _ws = null;
    if (online) {
      online = false;
      notifyListeners();
    }
    _retry = Timer(const Duration(seconds: 3), () {
      _retry = null;
      _open(turn);
    });
  }

  void _onMessage(Map m) {
    if (_closed) return;
    switch (m['t']) {
      case 'state':
        final me = Friend(m['me'] as Map);
        if (!online) checkRecents();
        online = true;
        name = me.name;
        pic = me.pic;
        logins = [...?((m['me'] as Map)['logins'] as List?)?.cast<String>()];
        List<Friend> list(String k) => [for (final f in m[k] as List) Friend(f as Map)];
        friends = list('friends');
        requests = list('requests');
        calls = list('calls');
        _keep();
        notifyListeners();
      case 'say':
        said.add(m['text'] as String);
      case 'unknown':
        said.add('서버에 내 아이디가 없어요. 다시 등록해 주세요.');
        leave();
    }
  }

  void _send(Map m) {
    if (_ws == null || !online) return said.add('서버에 연결하는 중이에요. 잠시 뒤에 다시 눌러 주세요.');
    _ws!.add(jsonEncode(m));
  }

  void rename(String v) => _send({'t': 'name', 'name': v});
  void add(String v) => _send({'t': 'add', 'id': v});
  void accept(String v) => _send({'t': 'accept', 'id': v});
  void reject(String v) => _send({'t': 'reject', 'id': v});
  void remove(String v) => _send({'t': 'remove', 'id': v});
  void call(String v, String room) => _send({'t': 'call', 'id': v, 'room': room});
  void answered(String room) {
    if (calls.any((c) => c.room == room)) _send({'t': 'done', 'room': room});
  }

  File? thumb(Recent r) => _dir == null ? null : File('${_dir!.path}/thumbs/${r.code}-${r.at.millisecondsSinceEpoch}.jpg');

  Future<void> remember(Recent r, Uint8List? jpg) async {
    final old = recents.where((o) => o.code == r.code).toList();
    recents = [r, ...recents.where((o) => o.code != r.code)];
    while (recents.length > 12) {
      old.add(recents.removeLast());
    }
    final f = thumb(r);
    if (jpg != null && f != null) {
      await f.parent.create(recursive: true);
      await f.writeAsBytes(jpg);
    }
    await _drop(old.where((o) => thumb(o)?.path != f?.path));
  }

  /// 기록을 저장하고, 빠진 기록의 작은 사진을 지운다.
  Future<void> _drop(Iterable<Recent> old) async {
    for (final o in old) {
      final t = thumb(o);
      if (t != null && await t.exists()) await t.delete();
    }
    await _prefs?.setString('recents', jsonEncode([for (final r in recents) r.toJson()]));
    if (!_closed) notifyListeners();
  }

  /// 남은 기간을 서버에 물어 고치고, 기간이 지나 서버에서 지워진 사진은 기록에서도 뺀다.
  Future<void> checkRecents() async {
    final gone = <Recent>[];
    for (final at in {for (final r in recents) r.server}) {
      final mine = recents.where((r) => r.server == at).toList();
      try {
        final left = await _post(Uri.parse(at).resolve('/api/rooms/left'), utf8.encode(jsonEncode([for (final r in mine) r.code])));
        final now = DateTime.now();
        for (final r in mine) {
          final ms = left[r.code] as int?;
          if (ms != null) {
            r.until = now.add(Duration(milliseconds: ms));
          } else if (now.isAfter(r.until)) {
            gone.add(r); // 기간이 남았는데 없다고 하면 서버 쪽 문제일 수 있어 남겨 둔다
          }
        }
      } catch (_) {} // 연결이 안 되면 알던 날짜를 그대로 쓴다
    }
    if (_closed) return;
    recents = recents.where((r) => !gone.contains(r)).toList();
    await _drop(gone);
  }

  @override
  void dispose() {
    disconnect();
    _closed = true;
    said.close();
    super.dispose();
  }
}

/// 달력 날짜로 센 남은 날
int daysLeft(DateTime until) {
  final n = DateTime.now();
  return DateTime.utc(until.year, until.month, until.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
}

String vanishes(DateTime until) => switch (daysLeft(until)) {
  < 0 => '곧 사라져요',
  0 => '오늘 사라져요',
  1 => '내일 사라져요',
  final d => '$d일 뒤 사라져요',
};

String ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return '방금 전';
  if (d.inHours < 1) return '${d.inMinutes}분 전';
  if (d.inDays < 1) return '${d.inHours}시간 전';
  if (d.inDays < 2) return '어제';
  if (d.inDays < 7) return '${d.inDays}일 전';
  if (d.inDays < 14) return '지난주';
  return '${t.month}월 ${t.day}일';
}
