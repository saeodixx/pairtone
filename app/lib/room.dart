import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'edits.dart';
import 'retouch.dart';
import 'touch.dart';

class Person {
  Person(Map j) : id = j['id'] as String, name = j['name'] as String, user = j['user'] as String?, pic = j['pic'] as String?;
  final String id, name;
  final String? user, pic; // 등록한 친구의 아이디와 프로필 사진
  ui.Color color = const ui.Color(0xffffffff); // 나는 흰색, 친구는 들어온 차례대로
  ui.Offset? cursor; // 자르기 전 사진 기준 0..1
  String? holding; // 지금 만지고 있는 항목
}

class ServerException implements Exception {
  ServerException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 초대 링크를 (서버 주소, 방 코드)로 나눈다. 코드만 넣으면 [fallback] 서버를 쓴다.
(Uri, String)? parseInvite(String text, Uri? fallback) {
  final m = RegExp(r'(https?://[^\s/]+)/r/([a-z0-9]{8})(?![a-z0-9])').firstMatch(text);
  if (m != null) {
    final u = Uri.tryParse(m[1]!);
    return u == null || u.host.isEmpty ? null : (u, m[2]!);
  }
  final code = text.replaceAll(RegExp(r'\s'), '').toLowerCase();
  return fallback != null && RegExp(r'^[a-z0-9]{8}$').hasMatch(code) ? (fallback, code) : null;
}

/// 쉬던 서버가 깨어나 답할 때까지 기다리는 시간
const wakeLimit = Duration(seconds: 90);

Future<String> createRoom(Uri server) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final res = await (await http.postUrl(server.resolve('/api/rooms'))).close().timeout(wakeLimit);
    if (res.statusCode != 200) throw ServerException('서버가 방을 만들지 못했어요. (${res.statusCode})');
    return (jsonDecode(await utf8.decodeStream(res)) as Map)['id'] as String;
  } on ServerException {
    rethrow;
  } catch (_) {
    throw ServerException('서버에 연결할 수 없어요. 주소가 맞는지, 서버가 켜져 있는지 확인해 주세요.');
  } finally {
    http.close(force: true);
  }
}

/// 친구 색. 첫 친구는 늘 주황.
const friendColors = [ui.Color(0xffff5b2e), ui.Color(0xff3d6bff), ui.Color(0xffffb224), ui.Color(0xff12a87b), ui.Color(0xffc98d5e), ui.Color(0xffe5484d)];

/// 얼굴을 찾았는지
enum FaceState { looking, found, none }

/// 친구가 드나든 소식. here는 내가 들어왔을 때 이미 있던 친구
enum News { came, here, left }

/// 사진 위 한 곳에 잠깐 뜨는 이모지. at은 자르기 전 사진 기준 0..1
class Reaction {
  Reaction(this.by, this.emoji, this.at);
  final Person by;
  final String emoji;
  final ui.Offset at;
}

/// 보정 기록 한 줄. after는 그때의 보정 전체라서 그대로 돌아갈 수 있다.
class Step {
  Step(this.keys, this.after, {this.who, this.mine = false, this.label}) : at = DateTime.now();
  final Set<String> keys;
  final Edits after;
  final Person? who;
  final bool mine;
  final String? label; // 보정이 아닌 줄의 이름
  final DateTime at;

  static String kind(String key) => isTouch(key)
      ? 'touch'
      : key == 'filterAmt'
      ? 'filter'
      : key == 'aiAmt'
      ? 'ai'
      : key;
  Set<String> get kinds => {for (final k in keys) kind(k)};
}

typedef _Undo = ({Map<String, Object> before, Map<String, Object> after});

class Room extends ChangeNotifier {
  Room(this.server, this.code, this.name, {this.token, this.finder}) {
    _connect();
  }
  final Uri server;
  final String code, name;
  final String? token;

  /// 끊겼다 다시 붙을 때 서버가 내 예전 접속을 알아보는 열쇠. 남에게는 알리지 않는다.
  final _key = [for (var i = 0; i < 4; i++) math.Random.secure().nextInt(1 << 32).toRadixString(36)].join();

  /// 사진에서 얼굴 윤곽을 찾는 함수. 테스트에서는 바꿔 끼운다.
  final Future<List<double>> Function(ui.Image)? finder;

  final people = <String, Person>{};

  /// 이 방에서 한 번이라도 만난 사람
  final met = <String, Person>{};

  /// 커서만 움직일 때 화면 전체를 다시 그리지 않기 위한 신호
  final cursors = ValueNotifier(0);

  /// 마지막으로 들어오거나 나간 친구
  final news = ValueNotifier<({News kind, Person who})?>(null);

  /// 지금 사진 위에 떠 있는 이모지
  final reactions = ValueNotifier<List<Reaction>>(const []);
  final _fading = <Timer>{};
  DateTime? _reacted;

  /// 이 방에서 친구의 이모지를 볼지
  bool hear = true;

  /// 이 방에 들어온 뒤의 보정 기록. 오래된 것이 앞이다.
  final log = <Step>[];
  bool _wasTogether = false, _entered = false;

  /// 친구와 같이 있는지. 연결이 끊긴 동안에는 끊기기 직전을 따른다.
  bool get together => online ? people.isNotEmpty : _wasTogether;
  Person? me;
  bool online = false;
  Map? photo;
  Uint8List? original;
  ui.Image? image;
  Retouch? fx; // 피부·얼굴 보정 준비가 끝나면 생긴다
  FaceState faceState = FaceState.looking;
  Edits edits = Edits();
  double? progress; // 올리기·받기 진행률
  String? error;

  WebSocket? _ws;
  Timer? _retry, _flushTimer, _cursorTimer;
  bool _closed = false;
  int _n = 0, _load = 0, _turn = 0;
  final _queued = <String>{};

  /// 서버가 아직 확인하지 않은 내 수정. 확인 전에는 남의 값으로 덮지 않아야 순서가 맞는다.
  final _pending = <String, int>{};
  Map<String, Object>? _before;
  final _undo = <_Undo>[], _redo = <_Undo>[];
  ui.Offset? _cursor;

  /// 자르기·색·필터는 되돌리기도 혼자일 때만 된다
  bool _allowed(_Undo u) => !together || u.before.keys.every(isFace);
  bool get canUndo => _undo.isNotEmpty && _allowed(_undo.last);
  bool get canRedo => _redo.isNotEmpty && _allowed(_redo.last);
  String get invite => server.resolve('/r/$code').toString();
  String get fileName => (photo?['name'] as String? ?? 'photo').replaceFirst(RegExp(r'\.[^.]*$'), '');

  Future<void> _connect() async {
    try {
      final url = server.replace(scheme: server.scheme == 'https' ? 'wss' : 'ws', path: '/ws/$code');
      final ws = await WebSocket.connect(url.toString()).timeout(const Duration(seconds: 8));
      if (_closed) {
        await ws.close();
        return;
      }
      _ws = ws..pingInterval = const Duration(seconds: 15);
      ws.add(jsonEncode({'t': 'hello', 'name': name, 'token': ?token, 'key': _key}));
      ws.listen((d) => _onMessage(jsonDecode(d as String) as Map), onDone: () => _lost(ws), onError: (_) {});
    } catch (_) {
      _lost(null);
    }
  }

  void _lost(WebSocket? ws) {
    if (_closed || (ws != null && ws != _ws)) return;
    _ws = null;
    if (online) _wasTogether = people.isNotEmpty;
    online = false;
    people.clear();
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 2), _connect);
    notifyListeners();
  }

  void _send(Map m) => _ws?.add(jsonEncode(m));

  void _onMessage(Map m) {
    if (_closed) return;
    final who = people[m['by']];
    switch (m['t']) {
      case 'welcome':
        me = Person(m['me'] as Map);
        people.clear();
        for (final p in m['people'] as List) {
          _enter(Person(p as Map));
        }
        online = true;
        final same = photo != null && photo!['id'] == (m['photo'] as Map?)?['id'];
        // 끊긴 동안 내가 바꾼 것만 다시 얹는다
        final mine = same
            ? {
                for (final k in {..._pending.keys, ..._queued}) k: edits.get(k),
              }
            : <String, Object>{};
        _pending.clear();
        _queued.clear();
        if (same) {
          edits = Edits.fromJson(m['edits'] as Map);
          if (mine.isNotEmpty) _apply(mine);
          final missed = log.isEmpty ? const <String, Object>{} : _diff(edits, log.last.after);
          if (missed.isNotEmpty) _note(missed.keys, label: '끊긴 동안 바뀐 보정');
        } else {
          _setPhoto(m['photo'] as Map?, m['edits'] as Map, '들어왔을 때');
        }
        if (!_entered && people.isNotEmpty) news.value = (kind: News.here, who: people.values.first);
        _entered = true;
      case 'photo':
        _setPhoto(m['photo'] as Map, m['edits'] as Map, '사진 올리기');
      case 'join':
        final p = Person(m['who'] as Map);
        _enter(p);
        news.value = (kind: News.came, who: p);
      case 'face':
        final f = _floats(m['face']);
        if (m['photo'] != photo?['id'] || f.isEmpty) return;
        photo!['face'] = f; // 사진을 아직 받는 중이면 다 받은 뒤에 쓴다
        if (image != null) _prepare(f);
        return;
      case 'leave':
        final gone = people.remove(m['id']);
        cursors.value++;
        if (gone != null) news.value = (kind: News.left, who: gone);
      case 'ack':
        _pending.removeWhere((_, n) => n == m['n']);
        return;
      case 'set':
        final fresh = <String>[];
        (m['patch'] as Map).forEach((k, v) {
          if (_pending.containsKey(k) || _queued.contains(k)) return;
          edits.set(k as String, v);
          fresh.add(k);
        });
        if (fresh.isNotEmpty) _note(fresh, who: who);
      case 'react':
        final e = m['e'];
        if (hear && who != null && reacts.contains(e)) _show(Reaction(who, e as String, ui.Offset((m['x'] as num).toDouble(), (m['y'] as num).toDouble())));
        return;
      case 'cursor':
        who?.cursor = m['x'] == null ? null : ui.Offset((m['x'] as num).toDouble(), (m['y'] as num).toDouble());
        cursors.value++;
        return;
      case 'hold':
        who?.holding = m['key'] as String?;
    }
    notifyListeners();
  }

  void _enter(Person p) {
    final used = {for (final o in people.values) o.color};
    p.color = friendColors.firstWhere((c) => !used.contains(c), orElse: () => friendColors[people.length % friendColors.length]);
    people[p.id] = p;
    met[p.user ?? p.name] = p;
  }

  static List<double> _floats(Object? l) => [for (final v in l as List) (v as num).toDouble()];

  /// 얼굴 위치를 정하고 피부·얼굴 보정을 준비한다. 서버에 이미 있으면 그 위치를 쓴다.
  Future<void> _prepare(List<double>? points) async {
    final img = image!, token = _load, turn = ++_turn;
    bool stale() => _closed || token != _load || turn != _turn;
    try {
      if (points == null) {
        faceState = FaceState.looking;
        points = finder == null ? const [] : await finder!(img);
        if (stale()) return;
        if (finder != null) _send({'t': 'face', 'photo': photo!['id'], 'face': points});
      }
      if (fx != null && listEquals(fx!.face?.raw ?? const <double>[], points)) return;
      final made = await Retouch.build(img, points);
      if (stale()) return made.dispose();
      final old = fx;
      fx = made;
      faceState = made.face == null ? FaceState.none : FaceState.found;
      notifyListeners();
      // 아직 화면에 남아 있을 수 있어 다음 장면이 그려진 뒤에 치운다
      if (old != null) Timer(const Duration(seconds: 1), old.dispose);
    } catch (e) {
      debugPrint('얼굴·피부 보정 준비 실패: $e');
      if (stale()) return;
      if (points == null) return _prepare(const []);
      faceState = FaceState.none;
      notifyListeners();
    }
  }

  void _setPhoto(Map? p, Map e, String label) {
    photo = p;
    edits = Edits.fromJson(e);
    log.clear();
    if (p != null) _note(const [], label: label);
    _pending.clear();
    _queued.clear();
    _undo.clear();
    _redo.clear();
    _before = null;
    image?.dispose();
    image = null;
    fx?.dispose();
    fx = null;
    _load++;
    original = null;
    error = null;
    if (p != null) _fetch(p);
  }

  Future<void> _fetch(Map p) async {
    final token = ++_load;
    bool stale() => _closed || token != _load;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    progress = 0;
    try {
      final res = await (await http.getUrl(server.resolve('/api/rooms/$code/photo/${p['id']}'))).close();
      if (res.statusCode != 200) throw ServerException('사진을 받지 못했어요.');
      final out = BytesBuilder(copy: false);
      await for (final c in res) {
        if (stale()) return;
        out.add(c);
        _progress(out.length / (p['size'] as num));
      }
      final bytes = out.takeBytes();
      final decoded = await decode(bytes);
      if (stale()) return decoded.dispose();
      original = bytes;
      image = decoded;
      final known = photo?['face'] as List?;
      _prepare(known == null || known.isEmpty ? null : _floats(known));
    } on ServerException catch (e) {
      if (!stale()) error = e.message;
    } catch (_) {
      if (!stale()) error = '사진을 받다가 연결이 끊겼어요.';
    } finally {
      http.close(force: true);
      if (!stale()) {
        progress = null;
        notifyListeners();
      }
    }
  }

  void retryPhoto() {
    if (photo == null) return;
    error = null;
    _fetch(photo!);
    notifyListeners();
  }

  void _progress(double v) {
    v = v.clamp(0, 1);
    if (progress == null || v - progress! > 0.02 || v == 1) {
      progress = v;
      notifyListeners();
    }
  }

  static Future<ui.Image> decode(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final f = await codec.getNextFrame();
      codec.dispose();
      return f.image;
    } catch (_) {
      throw ServerException('이 기기에서 열 수 없는 사진 형식이에요.');
    }
  }

  /// 고른 파일의 바이트를 줄이지 않고 그대로 올린다.
  Future<void> upload(Uint8List bytes, String fileName) async {
    (await decode(bytes)).dispose();
    final before = _load;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      progress = 0;
      notifyListeners();
      final req = await http.postUrl(server.resolve('/api/rooms/$code/photo'));
      req.contentLength = bytes.length;
      req.headers.set('x-name', Uri.encodeComponent(fileName));
      const step = 64 * 1024;
      for (var i = 0; i < bytes.length; i += step) {
        req.add(Uint8List.sublistView(bytes, i, i + step > bytes.length ? bytes.length : i + step));
        await req.flush();
        if (!_closed) _progress(i / bytes.length);
      }
      final res = await req.close();
      final body = await utf8.decodeStream(res);
      if (res.statusCode != 200) throw ServerException((jsonDecode(body) as Map)['error'] as String? ?? '올리지 못했어요.');
    } on ServerException {
      rethrow;
    } catch (_) {
      throw ServerException('사진을 올리다가 연결이 끊겼어요. 다시 시도해 주세요.');
    } finally {
      http.close(force: true);
      // 성공했으면 서버가 보낸 'photo' 메시지가 이어서 받기를 진행한다
      if (!_closed) {
        if (_load == before) progress = null;
        notifyListeners();
      }
    }
  }

  /// 드래그 중에는 change를 여러 번, 손을 떼면 commit 한 번. 되돌리기는 commit 단위.
  void change(Map<String, Object> patch) {
    _before ??= {};
    for (final k in patch.keys) {
      _before!.putIfAbsent(k, () => edits.get(k));
    }
    _apply(patch);
    notifyListeners();
  }

  void commit() {
    final b = _before;
    _before = null;
    if (b == null) return;
    b.removeWhere((k, v) => jsonEncode(v) == jsonEncode(edits.get(k)));
    if (b.isEmpty) return;
    _undo.add((before: b, after: {for (final k in b.keys) k: edits.get(k)}));
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    _note(b.keys, who: me, mine: true);
    notifyListeners();
  }

  void set(Map<String, Object> patch) {
    commit();
    change(patch);
    commit();
  }

  void undo() {
    commit();
    if (!canUndo) return;
    final u = _undo.removeLast();
    _redo.add(u);
    _apply(u.before);
    _note(u.before.keys, who: me, mine: true);
    notifyListeners();
  }

  void redo() {
    if (!canRedo) return;
    final u = _redo.removeLast();
    _undo.add(u);
    _apply(u.after);
    _note(u.after.keys, who: me, mine: true);
    notifyListeners();
  }

  /// [to]로 만들려면 [from]에서 바꿔야 하는 값
  static Map<String, Object> _diff(Edits from, Edits to) => {
    for (final k in {...to.values.keys, 'filter', 'filterAmt', 'ai', 'aiAmt', 'geo', ...from.touches.keys, ...to.touches.keys})
      if (jsonEncode(from.get(k)) != jsonEncode(to.get(k))) k: to.get(k),
  };

  /// 기록에 남긴다. 같은 사람이 같은 것을 이어서 만지면 한 줄로 합친다.
  void _note(Iterable<String> keys, {Person? who, bool mine = false, String? label}) {
    var step = Step({...keys}, edits.copy(), who: who, mine: mine, label: label);
    final last = log.lastOrNull;
    if (last != null && label == null && last.label == null && last.mine == mine && last.who?.id == who?.id && setEquals(last.kinds, step.kinds)) {
      log.removeLast();
      step = Step({...last.keys, ...keys}, step.after, who: who, mine: mine);
    }
    log.add(step);
    if (log.length > 60) log.removeAt(0);
  }

  /// [s]로 돌아갈 때 바뀌는 값. 같이 있을 때는 얼굴 보정만 돌아간다.
  Map<String, Object> _back(Step s) => _diff(edits, s.after)..removeWhere((k, _) => together && !isFace(k));
  bool canRewind(Step s) => _back(s).isNotEmpty;

  /// 기록의 그때로 돌아간다. 보통 보정처럼 친구에게 전해지고 되돌리기도 된다.
  void rewind(Step s) {
    commit();
    final patch = _back(s);
    if (patch.isEmpty) return;
    _undo.add((before: {for (final k in patch.keys) k: edits.get(k)}, after: patch));
    _redo.clear();
    _apply(patch);
    _note(patch.keys, who: me, mine: true, label: '기록으로 돌아가기');
    notifyListeners();
  }

  /// 사진 위 한 곳에 이모지를 띄운다. 너무 잦거나 혼자면 보내지 않고 false
  bool react(String emoji, ui.Offset at) {
    final now = DateTime.now();
    if (!online || people.isEmpty || (_reacted != null && now.difference(_reacted!).inMilliseconds < 400)) return false;
    _reacted = now;
    at = ui.Offset(at.dx.clamp(0.0, 1.0), at.dy.clamp(0.0, 1.0));
    _send({'t': 'react', 'e': emoji, 'x': at.dx, 'y': at.dy});
    _show(Reaction(me!, emoji, at));
    return true;
  }

  void _show(Reaction r) {
    reactions.value = [...reactions.value, r];
    late final Timer t;
    t = Timer(const Duration(milliseconds: 2500), () {
      _fading.remove(t);
      reactions.value = [
        for (final o in reactions.value)
          if (!identical(o, r)) o,
      ];
    });
    _fading.add(t);
  }

  void _apply(Map<String, Object> patch) {
    patch.forEach(edits.set);
    _queued.addAll(patch.keys);
    _flushTimer ??= Timer(const Duration(milliseconds: 33), _flush);
  }

  void _flush() {
    _flushTimer = null;
    if (!online || photo == null || _queued.isEmpty) return;
    // 터치 보정은 한 획이 길어서 서버가 받는 크기에 맞게 나눠 보낸다
    final strokes = _queued.where(isTouch).toList(), rest = _queued.where((k) => !isTouch(k)).toList();
    for (final part in [if (rest.isNotEmpty) rest, for (var i = 0; i < strokes.length; i += 8) strokes.sublist(i, math.min(i + 8, strokes.length))]) {
      final n = ++_n;
      _send({
        't': 'set',
        'n': n,
        'photo': photo!['id'],
        'patch': {for (final k in part) k: edits.get(k)},
      });
      for (final k in part) {
        _pending[k] = n;
      }
    }
    _queued.clear();
  }

  void hold(String? key) => _send({'t': 'hold', 'key': key});

  void cursor(ui.Offset? p) {
    _cursor = p;
    _cursorTimer ??= Timer(const Duration(milliseconds: 40), () {
      _cursorTimer = null;
      _send({'t': 'cursor', 'x': _cursor?.dx, 'y': _cursor?.dy});
    });
  }

  @override
  void dispose() {
    _flush();
    _closed = true;
    _retry?.cancel();
    _flushTimer?.cancel();
    _cursorTimer?.cancel();
    _ws?.close();
    image?.dispose();
    fx?.dispose();
    for (final t in _fading) {
      t.cancel();
    }
    cursors.dispose();
    news.dispose();
    reactions.dispose();
    super.dispose();
  }
}
