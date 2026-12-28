import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import 'account.dart';
import 'edits.dart';
import 'friends.dart';
import 'history.dart';
import 'home.dart';
import 'main.dart';
import 'react.dart';
import 'render.dart';
import 'room.dart';
import 'saved.dart';
import 'stage.dart';
import 'touch.dart';
import 'ui.dart';

const _tabs = ['AI', '피부', '얼굴', '터치', '보정', '필터', '자르기'];
const _ai = 0, _skin = 1, _face = 2, _touch = 3, _tone = 4, _crop = 6;

/// 친구와 같이 있을 때 쓸 수 있는 탭
const _shared = {_skin, _face, _touch};

class Editor extends StatefulWidget {
  const Editor(this.room, this.account, {super.key, this.pick = false, this.save = false, this.called});
  final Room room;
  final Account account;

  /// 들어가자마자 사진첩을 연다
  final bool pick;

  /// 사진이 준비되면 저장 창을 연다
  final bool save;

  /// 방을 만들면서 이미 부른 친구
  final Friend? called;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  Room get room => widget.room;
  Renderer? renderer;
  int tab = _tone;
  double? ratio;
  bool compare = false, dragging = false;
  String group = faces.keys.first;

  // 터치 보정
  String tool = touchTools.keys.first;
  // 잡티는 작게, 밀기는 넓게 시작한다. 바꾼 크기는 도구마다 따로 기억한다
  final _size = {
    for (final t in touchTools.keys)
      t: t == 'heal'
          ? 6.0
          : t == 'push'
          ? 65.0
          : 40.0,
  };
  bool sizing = false;
  final _power = {for (final t in touchTools.entries) t.key: t.value.$4};

  /// 탭마다 마지막으로 고른 항목
  final _on = <String, String>{_tabs[_skin]: skins.first.key, _tabs[_tone]: adjusts.first.key, for (final e in faces.entries) e.key: e.value.first.key};
  late bool _pickSoon = widget.pick, _saveSoon = widget.save;

  // 친구 소식과 이모지
  ({News kind, Person who})? _news;
  Timer? _newsTimer, _waitTimer;
  Friend? _waiting; // 불러 놓고 기다리는 친구
  bool _warned = false; // 부르기 전 안내는 한 번만
  bool _dock = false;
  String? _emoji;
  Reaction? _felt; // 마지막으로 받은 이모지
  late final StreamSubscription<String> _said = widget.account.said.stream.listen(_say);

  @override
  void initState() {
    super.initState();
    _said;
    Renderer.load().then((r) {
      if (!mounted) return;
      setState(() => renderer = r);
      _first();
    });
    room
      ..hear = widget.account.hearReacts
      ..addListener(_first)
      ..news.addListener(_heard)
      ..reactions.addListener(_feel);
    if (widget.called != null) _wait(widget.called!);
    // 이 화면이 뜨기 전에 이미 연결됐을 수도 있다
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _first();
      if (room.news.value != null) _heard();
    });
  }

  void _first() {
    // 같이 있으면 얼굴 보정만. 자르던 중이었다면 거기까지 마무리한다
    if (room.together && !_shared.contains(tab)) {
      room
        ..commit()
        ..hold(null);
      setState(() {
        tab = _skin;
        dragging = compare = false;
      });
    }
    // 얼굴까지 찾은 뒤라야 보정이 빠지지 않고 저장된다
    if (_saveSoon && room.image != null && room.fx != null && renderer != null) {
      _saveSoon = false;
      _save();
    }
    if (!_pickSoon || !room.online) return;
    _pickSoon = false;
    if (room.photo == null) _pick();
  }

  void _heard() {
    final n = room.news.value;
    if (n == null) return;
    setState(() {
      _news = n;
      if (n.kind != News.left && n.who.user != null && n.who.user == _waiting?.id) _waiting = null;
      if (!room.together) {
        _dock = false;
        _emoji = null;
      }
    });
    _newsTimer?.cancel();
    _newsTimer = Timer(const Duration(seconds: 5), () => setState(() => _news = null));
  }

  void _feel() {
    final r = room.reactions.value.where((r) => r.by != room.me).lastOrNull;
    if (r != null && r != _felt && widget.account.buzzReacts) HapticFeedback.mediumImpact();
    if (r != _felt) setState(() => _felt = r);
  }

  void _wait(Friend f) {
    _waiting = f;
    _waitTimer?.cancel();
    _waitTimer = Timer(const Duration(seconds: 30), () => setState(() => _waiting = null));
  }

  @override
  void dispose() {
    room
      ..removeListener(_first)
      ..news.removeListener(_heard)
      ..reactions.removeListener(_feel);
    _newsTimer?.cancel();
    _waitTimer?.cancel();
    _said.cancel();
    super.dispose();
  }

  void _say(String m) {
    if (mounted) say(context, m);
  }

  bool _picking = false;

  Future<void> _pick() async {
    if (_picking) return; // 사진첩이 늦게 열릴 때 두 번 누르면 겹쳐 뜬다
    _picking = true;
    try {
      await _choose();
    } finally {
      _picking = false;
    }
  }

  Future<void> _choose() async {
    if (room.photo != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('사진을 바꿀까요?'),
          content: const Text('친구 화면의 사진도 함께 바뀌고, 지금까지 한 보정은 사라져요.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('사진 바꾸기')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      // 크기나 화질 옵션을 주지 않아야 원본 그대로 온다
      final f = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (f == null) return;
      await room.upload(await f.readAsBytes(), f.name);
    } on ServerException catch (e) {
      _say(e.message);
    } on PlatformException {
      _say('사진첩을 열지 못했어요. 사진 접근 권한을 확인해 주세요.');
    }
  }

  Uri? _pic(Person p) => p.pic == null ? null : room.server.resolve('/api/pic/${p.pic}');

  /// 같이 있으면 못 하게 되는 일이 있으니, 처음 부를 때 먼저 알려 준다
  void _invite() {
    if (_warned || room.together || room.image == null) return _friends();
    _warned = true;
    showPanel<void>(
      context,
      '친구를 부를까요?',
      (c) => [
        const Text('같이 있을 때는 얼굴 보정만 할 수 있어요. 자르기, 색, 필터는 지금 먼저 끝내 두면 그대로 남아요.', style: TextStyle(fontSize: 15, height: 1.55, color: dim)),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Pill('더 보정하기', () => Navigator.pop(c), strong: false, height: 56, wide: true)),
            const SizedBox(width: 10),
            Expanded(
              child: Pill(
                '친구 부르기',
                () {
                  Navigator.pop(c);
                  _friends();
                },
                height: 56,
                wide: true,
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _friends() => showPanel<void>(context, '친구 부르기', (c) => [_Invite(room, widget.account, _say, (f) => setState(() => _wait(f)))]);

  void _save() {
    final src = room.image!;
    final out = room.edits.geo.output(Size(src.width.toDouble(), src.height.toDouble()));
    var kind = 'jpg';
    showPanel<void>(
      context,
      '사진첩에 저장',
      (c) => [
        Text('${out.width.toInt()} × ${out.height.toInt()}, 원본 해상도 그대로 저장돼요.', style: const TextStyle(fontSize: 15, color: dim)),
        const SizedBox(height: 14),
        StatefulBuilder(
          builder: (_, set) => Column(
            children: [
              for (final (k, t, s) in [
                ('jpg', '보정한 사진, JPG', '고화질, 바로 공유하기 좋아요'),
                ('png', '보정한 사진, PNG', '압축 손실이 없고 용량이 커요'),
                ('raw', '보정 전 원본 파일', '올린 파일 그대로 받아요'),
              ])
                Semantics(
                  inMutuallyExclusiveGroup: true,
                  checked: kind == k,
                  child: Material(
                    color: kind == k ? raised : Colors.transparent,
                    borderRadius: BorderRadius.circular(22),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => set(() => kind = k),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 15, 18, 15),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 3),
                                  Text(s, style: const TextStyle(fontSize: 14, color: dim)),
                                ],
                              ),
                            ),
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: kind == k ? ink : const Color(0xff77777c), width: kind == k ? 7.5 : 1.7),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Pill(
          '저장하기',
          () {
            Navigator.pop(c);
            _export(kind);
          },
          icon: Ic.save,
          height: 56,
          wide: true,
        ),
      ],
    );
  }

  Future<void> _export(String kind) async {
    final progress = ValueNotifier<double?>(0);
    final nav = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('저장하는 중'),
          content: ValueListenableBuilder(
            valueListenable: progress,
            builder: (_, v, _) => LinearProgressIndicator(value: v, borderRadius: BorderRadius.circular(4), minHeight: 6),
          ),
        ),
      ),
    );
    // 저장 중에 친구가 사진을 바꿔도 안전하도록 지금 상태를 붙잡아 둔다
    final src = room.image!.clone();
    final fx = room.fx;
    final edits = room.edits.copy(), original = room.original!, name = room.fileName;
    String? message;
    Saved? saved;
    try {
      if (!await Gal.hasPermission() && !await Gal.requestPermission()) {
        message = '사진첩 권한을 허용해야 저장할 수 있어요.';
      } else {
        Uint8List bytes;
        var size = Size(src.width.toDouble(), src.height.toDouble());
        if (kind == 'raw') {
          bytes = original;
        } else {
          final full = await renderFull(renderer!, src, edits, fx: fx, onProgress: (v) => progress.value = v);
          progress.value = null;
          size = Size(full.width.toDouble(), full.height.toDouble());
          bytes = await encode(full, png: kind == 'png', original: original);
        }
        final as = kind == 'raw' ? name : '${name}_pairtone';
        await Gal.putImageBytes(bytes, name: as);
        saved = Saved(bytes: bytes, name: as, size: size);
      }
    } on GalException catch (e) {
      message = e.type == GalExceptionType.notEnoughSpace ? '저장 공간이 부족해요.' : '사진첩에 저장하지 못했어요.';
    } catch (e) {
      debugPrint('저장 실패: $e');
      message = '사진을 만들지 못했어요. 다시 시도해 주세요.';
    }
    src.dispose();
    if (!nav.mounted) return;
    nav.pop();
    if (saved != null) nav.push(MaterialPageRoute<void>(builder: (_) => saved!));
    if (message != null) _say(message);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: room,
    builder: (context, _) {
      final ready = room.image != null && renderer != null;
      return PopScope(
        canPop: tab != _crop || !ready,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => tab = _tone);
        },
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                _bar(ready),
                if (!room.online)
                  Container(
                    width: double.infinity,
                    color: raised,
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 18),
                    child: const Text('서버에 연결하는 중이에요. 바꾼 내용은 연결되면 친구에게 보여요.', style: TextStyle(fontSize: 14, height: 1.4)),
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(child: ready ? _stage() : _empty()),
                      if (_notice() case final n?) Positioned(top: 10, left: 10, right: 10, child: Center(child: n)),
                    ],
                  ),
                ),
                if (ready) _panel(),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _bar(bool ready) => SizedBox(
    height: 64,
    child: Row(
      children: [
        const SizedBox(width: 2),
        IcoButton(Ic.back, '나가기', () => Navigator.maybePop(context)),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final p in [?room.me, ...room.people.values])
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: Tooltip(
                      message: p == room.me ? '${p.name} (나)' : p.name,
                      child: Avatar(url: _pic(p), size: 38, ring: p.color, label: p.name),
                    ),
                  ),
              ],
            ),
          ),
        ),
        IcoButton(Ic.undo, '되돌리기', room.canUndo ? room.undo : null, size: 44),
        IcoButton(Ic.redo, '다시 하기', room.canRedo ? room.redo : null, size: 44),
        IcoButton(Ic.invite, '친구 부르기', _invite, size: 44),
        const SizedBox(width: 4),
        Pill('저장', ready ? _save : null),
        const SizedBox(width: 12),
      ],
    ),
  );

  /// 사진 위에 뜨는 소식 한 장. 친구 소식이 먼저고, 없으면 기다리는 친구
  Widget? _notice() {
    if (_news case final n?) {
      final more = room.people.length - 1, name = n.who.name;
      final (title, body) = switch (n.kind) {
        News.came => ('${withJosa(name, '이', '가')} 들어왔어요', '이제 얼굴 보정만 할 수 있어요'),
        News.here => (more > 0 ? '$name 외 $more명과 함께 있어요' : '${withJosa(name, '과', '와')} 함께 있어요', '이제 얼굴 보정만 할 수 있어요'),
        News.left => ('${withJosa(name, '이', '가')} 나갔어요', room.together ? '남은 친구와 계속 보정할 수 있어요' : '자르기, 색, 필터를 다시 쓸 수 있어요'),
      };
      return Notice(key: ValueKey(n), url: _pic(n.who), ring: n.who.color, name: name, title: title, body: body);
    }
    final f = _waiting;
    if (f == null) return null;
    return Notice(
      url: f.pic == null ? null : widget.account.picUrl(f.pic!),
      name: f.name,
      title: '${withJosa(f.name, '을', '를')} 불렀어요',
      body: '들어오면 바로 같이 보여요',
      action: Pill(
        '다시 부르기',
        () {
          widget.account.call(f.id, room.code);
          setState(() => _wait(f));
        },
        strong: false,
        height: 48,
      ),
    );
  }

  Widget _empty() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (room.error != null) ...[
            Text(room.error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
            const SizedBox(height: 20),
            Pill('다시 받기', room.retryPhoto, height: 54),
            const SizedBox(height: 10),
            Pill('다른 사진 올리기', _pick, strong: false, height: 54),
          ] else if (room.progress != null || room.photo != null || renderer == null) ...[
            const Text('원본 사진을 주고받는 중', style: TextStyle(fontSize: 17)),
            const SizedBox(height: 20),
            SizedBox(
              width: 220,
              child: LinearProgressIndicator(value: room.progress, minHeight: 6, borderRadius: BorderRadius.circular(4)),
            ),
          ] else ...[
            const Text('같이 보정할 사진을 골라요', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5)),
            const SizedBox(height: 10),
            const Text(
              '둘 중 아무나 올리면 바로 같이 보여요.\n줄이지 않고 원본 그대로 올라가요.',
              textAlign: TextAlign.center,
              style: TextStyle(color: dim, fontSize: 15, height: 1.6),
            ),
            const SizedBox(height: 26),
            Pill('사진 고르기', room.online ? _pick : null, icon: Ic.photo, height: 56),
            const SizedBox(height: 10),
            Pill('친구 먼저 부르기', _invite, strong: false, icon: Ic.invite, height: 56),
          ],
        ],
      ),
    ),
  );

  Widget _chip(String t) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(color: const Color(0xe61c1c1e), borderRadius: BorderRadius.circular(24)),
    child: Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
  );

  Widget _stage() {
    final split = tab == _ai && room.edits.ai != 'none' && room.edits.aiAmt > 0 && room.fx != null;
    return Stack(
      children: [
        Positioned.fill(
          child: Stage(
            room: room,
            renderer: renderer!,
            cropping: tab == _crop,
            ratio: ratio,
            plain: compare,
            split: split,
            brush: tab == _touch && !compare && _emoji == null ? (tool: tool, size: _size[tool]!, strength: _power[tool]!) : null,
            showBrush: sizing,
            onSpot: _emoji == null || !room.online || room.people.isEmpty ? null : (at) => room.react(_emoji!, at),
            onFull: () => _say('터치 보정이 가득 찼어요. 되돌리거나 초기화한 뒤에 더 할 수 있어요.'),
            guide: tab == _face && dragging && group != '메이크업' ? group : null,
          ),
        ),
        if (split) ...[
          Positioned(left: 12, top: 12, child: IgnorePointer(child: _chip('보정 전'))),
          Positioned(right: 12, top: 12, child: IgnorePointer(child: _chip('AI 보정'))),
        ],
        if (tab != _crop)
          Positioned(
            left: 12,
            bottom: 12,
            child: Row(
              children: [
                IcoButton(Ic.photo, '사진 바꾸기', room.online ? _pick : null, bg: const Color(0xe61c1c1e)),
                const SizedBox(width: 8),
                IcoButton(Ic.history, '보정 기록', () => showHistory(context, room), bg: const Color(0xe61c1c1e)),
              ],
            ),
          ),
        if (_felt != null || _emoji != null)
          Positioned(
            left: 12,
            top: 12,
            child: IgnorePointer(
              child: _felt == null
                  ? _chip('과한 곳을 톡 눌러요')
                  : Container(
                      padding: const EdgeInsets.fromLTRB(5, 5, 14, 5),
                      decoration: BoxDecoration(color: const Color(0xe61c1c1e), borderRadius: BorderRadius.circular(24)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Avatar(url: _pic(_felt!.by), size: 32, ring: _felt!.by.color, label: _felt!.by.name),
                          ),
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 130),
                            child: Text(
                              _felt!.by.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(_felt!.emoji, style: const TextStyle(fontSize: 18)),
                        ],
                      ),
                    ),
            ),
          ),
        if (room.online && room.people.isNotEmpty)
          Positioned(
            right: 0,
            top: 12,
            bottom: 64,
            child: Align(
              alignment: Alignment.centerRight,
              child: ReactDock(
                open: _dock,
                picked: _emoji,
                to: room.people.values.map((p) => p.name).join(', '),
                hint: !widget.account.knowsReacts,
                onOpen: (on) {
                  setState(() {
                    _dock = on;
                    if (!on) _emoji = null;
                  });
                  if (on && !widget.account.knowsReacts) widget.account.setReacts(knows: true);
                },
                onPick: (e) => setState(() => _emoji = e),
                onSettings: () => showReactSettings(context, widget.account, room),
              ),
            ),
          ),
        if (tab != _crop && !split)
          Positioned(
            right: 12,
            bottom: 12,
            child: Listener(
              onPointerDown: (_) => setState(() => compare = true),
              onPointerUp: (_) => setState(() => compare = false),
              onPointerCancel: (_) => setState(() => compare = false),
              child: _chip(compare ? '보정 전' : '누르고 비교'),
            ),
          ),
      ],
    );
  }

  Widget _panel() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        height: 206,
        child: switch (tab) {
          _ai => _aiPanel(),
          _skin => _tools(_tabs[_skin], skins),
          _face => _tools(group, faces[group]!),
          _touch => _touchPanel(),
          _tone => _tools(_tabs[_tone], adjusts),
          _crop => _cropPanel(),
          _ => _filters(),
        },
      ),
      SizedBox(
        height: 54,
        child: Row(
          children: [
            const SizedBox(width: 6),
            for (final (i, t) in _tabs.indexed)
              if (!room.together || _shared.contains(i))
                Expanded(
                  child: Semantics(
                    selected: i == tab,
                    button: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => tab = i),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Text(
                              t,
                              maxLines: 1,
                              style: TextStyle(fontSize: 16, color: i == tab ? ink : dim, fontWeight: i == tab ? FontWeight.w700 : FontWeight.w500),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    ],
  );

  Person? _holder(String key) => room.people.values.where((p) => p.holding == key).firstOrNull;

  /// 조절 칸 맨 위 한 줄. 친구가 만지는 중이면 그것부터 알려 준다.
  Widget _status(String? idle, {VoidCallback? reset}) {
    final who = room.people.values.where((p) => p.holding != null).firstOrNull;
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.only(left: 20, right: 8),
        child: Row(
          children: [
            if (who != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: who.color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: who == null
                  ? Text(
                      idle ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, color: dim),
                    )
                  : Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: who.name,
                            style: const TextStyle(color: ink, fontWeight: FontWeight.w700),
                          ),
                          TextSpan(text: '${withJosa(who.name, '이', '가').substring(who.name.length)} ${withJosa(adjustName(who.holding!), '을', '를')} 만지고 있어요'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, color: dim),
                    ),
            ),
            if (reset != null)
              TextButton(
                onPressed: reset,
                child: const Text('초기화', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tools(String id, List<Adjust> list) {
    final cur = list.firstWhere((a) => a.key == _on[id]), v = room.edits.values[cur.key]!;
    final needsFace = tab == _face && room.faceState != FaceState.found;
    void clear() => room.set({cur.key: 0});
    return Column(
      children: [
        if (tab == _face)
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(left: 12),
                    children: [
                      for (final g in faces.keys)
                        InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => setState(() => group = g),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            child: Center(
                              child: Text(
                                g,
                                style: TextStyle(fontSize: 14, color: g == group ? ink : dim, fontWeight: g == group ? FontWeight.w700 : FontWeight.w500),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (v != 0)
                  TextButton(
                    onPressed: clear,
                    child: const Text('초기화', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  ),
                const SizedBox(width: 8),
              ],
            ),
          )
        else
          _status(room.fx == null && tab == _skin ? '피부를 살펴보는 중이에요' : cur.name, reset: v == 0 ? null : clear),
        if (needsFace)
          Expanded(
            child: Center(
              child: Text(
                room.faceState == FaceState.looking ? '얼굴을 찾는 중이에요' : '얼굴을 찾지 못했어요.\n눈, 코, 입이 다 보이는 사진에서 쓸 수 있어요.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, height: 1.6, color: dim),
              ),
            ),
          )
        else ...[
          _strip([
            for (final a in list)
              _tool(a.key, a.name, a.icon, a.key == cur.key, () => setState(() => _on[id] = a.key), value: room.edits.values[a.key]!, signed: a.min < 0),
          ]),
          _slider(cur.key, cur.name, cur.min, 100, v.toDouble(), (n) => room.change({cur.key: n.round()}), label: _signed(v, cur.min < 0)),
        ],
      ],
    );
  }

  Widget _touchPanel() {
    final t = touchTools[tool]!, mine = room.edits.touches.keys;
    return Column(
      children: [
        _status(
          room.fx == null ? '사진을 살펴보는 중이에요' : '${t.$2}. 두 손가락으로 확대해요',
          reset: mine.isEmpty ? null : () => room.set({for (final k in mine.toList()) k: false}),
        ),
        _strip([for (final e in touchTools.entries) _tool('touch-${e.key}', e.value.$1, e.value.$3, e.key == tool, () => setState(() => tool = e.key))]),
        Row(
          children: [
            Expanded(child: _small('크기', _size[tool]!, (v) => setState(() => _size[tool] = v), hold: (on) => setState(() => sizing = on))),
            Expanded(child: _small('세기', _power[tool]!.toDouble(), (v) => setState(() => _power[tool] = v.round()))),
          ],
        ),
      ],
    );
  }

  /// 붓 크기와 세기. 내 붓에만 해당해서 친구에게 보내지 않는다.
  Widget _small(String name, double value, void Function(double) onChanged, {void Function(bool)? hold}) => SizedBox(
    height: 54,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          Text(name, style: const TextStyle(fontSize: 14, color: dim)),
          const SizedBox(width: 4),
          Expanded(
            child: SliderTheme(
              data: _sliderLook(0),
              child: Slider(
                key: Key('brush-$name'),
                min: 1,
                max: 100,
                value: value,
                semanticFormatterCallback: (v) => '$name ${v.round()}',
                onChangeStart: (_) => hold?.call(true),
                onChanged: onChanged,
                onChangeEnd: (_) => hold?.call(false),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  static SliderThemeData _sliderLook(double zero) => SliderThemeData(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    trackHeight: 4,
    trackShape: _Track(zero),
    activeTrackColor: ink,
    inactiveTrackColor: const Color(0xff3a3a3e),
    thumbColor: ink,
    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 12, elevation: 0, pressedElevation: 0),
    overlayColor: const Color(0x1fffffff),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
  );

  static String _signed(int v, bool signed) => signed && v > 0 ? '+$v' : '$v';

  Widget _strip(List<Widget> children) => SizedBox(
    height: 104,
    child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 4, 12, 0), children: children),
  );

  Widget _tool(String key, String name, String icon, bool on, VoidCallback onTap, {int value = 0, bool signed = false}) {
    final who = on ? null : _holder(key);
    return Semantics(
      button: true,
      selected: on,
      label: '$name ${value == 0 ? '' : _signed(value, signed)}',
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('tool-$key'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 72,
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(color: on ? ink : raised, shape: BoxShape.circle),
                    child: Center(
                      child: value == 0
                          ? Ico(icon, color: on ? night : ink)
                          : Text(
                              _signed(value, signed),
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: on ? night : ink),
                            ),
                    ),
                  ),
                  if (who != null)
                    Positioned(
                      right: -5,
                      top: -5,
                      child: Avatar(url: _pic(who), size: 26, ring: who.color, label: who.name),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                name,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(fontSize: 13, color: on ? ink : dim, fontWeight: on ? FontWeight.w700 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slider(
    String key,
    String name,
    double min,
    double max,
    double value,
    void Function(double) onChanged, {
    double reset = 0,
    String? label,
    String? lead,
  }) {
    return SizedBox(
      height: 54,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            if (lead != null) Text(lead, style: const TextStyle(fontSize: 14, color: dim)),
            if (lead != null) const SizedBox(width: 14),
            Expanded(
              child: SliderTheme(
                data: _sliderLook(-min / (max - min)),
                child: Slider(
                  key: Key(key),
                  min: min,
                  max: max,
                  value: value.clamp(min, max),
                  semanticFormatterCallback: (v) => '$name ${v.round()}',
                  onChangeStart: (_) {
                    setState(() => dragging = true);
                    room.hold(key);
                  },
                  onChanged: onChanged,
                  onChangeEnd: (_) {
                    setState(() => dragging = false);
                    room.commit();
                    room.hold(null);
                  },
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () {
                onChanged(reset);
                room.commit();
              },
              child: SizedBox(
                width: 54,
                child: Text(
                  label ?? '${value.round()}',
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, fontFeatures: [ui.FontFeature.tabularFigures()]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _aiPanel() {
    final e = room.edits, on = e.ai != 'none';
    final wait = room.fx == null;
    return Column(
      children: [
        _status(
          wait
              ? '사진을 살펴보는 중이에요'
              : on && room.faceState == FaceState.none && e.ai != 'color' && e.ai != 'sharp'
              ? (e.ai == 'all' ? '얼굴이 안 보여서 색과 선명함만 맞췄어요' : '얼굴이 보이는 사진에서 쓸 수 있어요')
              : on
              ? ais[e.ai]!.$3
              : room.faceState == FaceState.none
              ? '얼굴이 안 보여요. 색감과 선명하게를 쓸 수 있어요'
              : '무엇을 맡길지 골라요',
          reset: on ? () => room.set({'ai': 'none', 'aiAmt': 80}) : null,
        ),
        _strip([
          for (final a in ais.entries)
            _tool('ai-${a.key}', a.value.$1, a.value.$2, e.ai == a.key, () => room.set({'ai': e.ai == a.key ? 'none' : a.key, if (e.aiAmt == 0) 'aiAmt': 80})),
        ]),
        if (on) _slider('aiAmt', 'AI 보정 세기', 0, 100, e.aiAmt.toDouble(), (v) => room.change({'aiAmt': v.round()}), reset: 80),
      ],
    );
  }

  Widget _filters() => Column(
    children: [
      Expanded(
        child: FilterStrip(room: room, renderer: renderer!),
      ),
      if (room.edits.filter != 'none')
        _slider('filterAmt', '필터 세기', 0, 100, room.edits.filterAmt.toDouble(), (v) => room.change({'filterAmt': v.round()}), reset: 100, lead: '세기')
      else
        const SizedBox(height: 54),
    ],
  );

  void _setRatio(double? r) {
    setState(() => ratio = r);
    if (r == null) return;
    final f = room.edits.geo.frame(Size(room.image!.width.toDouble(), room.image!.height.toDouble()));
    final w = math.min(1.0, r * f.height / f.width), h = w * f.width / r / f.height;
    room.set({'geo': room.edits.geo.copyWith(crop: Rect.fromLTWH((1 - w) / 2, (1 - h) / 2, w, h)).toJson()});
  }

  Widget _cropPanel() {
    final g = room.edits.geo, src = room.image!;
    Widget act(String icon, String t, VoidCallback f) => Expanded(child: Pill(t, f, strong: false, icon: icon, height: 48, wide: true));
    return Column(
      children: [
        const SizedBox(height: 14),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final (n, r) in [
                ('자유', null),
                ('원본', g.frame(Size(src.width.toDouble(), src.height.toDouble())).aspectRatio),
                ('4:5', 4 / 5),
                ('1:1', 1.0),
                ('3:4', 3 / 4),
                ('9:16', 9 / 16),
                ('16:9', 16 / 9),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Semantics(
                    selected: ratio == r,
                    child: Pill(n, () => _setRatio(r), strong: ratio == r),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _slider(
          'geo',
          '수평',
          -45,
          45,
          g.angle,
          (v) => room.change({'geo': room.edits.geo.copyWith(angle: (v * 2).round() / 2).toJson()}),
          label: '${g.angle.toStringAsFixed(g.angle == g.angle.roundToDouble() ? 0 : 1)}°',
          lead: '수평',
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              act(Ic.turn, '90° 회전', () {
                setState(() => ratio = null);
                room.set({'geo': g.turned().toJson()});
              }),
              const SizedBox(width: 8),
              act(Ic.flip, '뒤집기', () => room.set({'geo': g.flipped().toJson()})),
              const SizedBox(width: 8),
              act(Ic.reset, '처음으로', () {
                setState(() => ratio = null);
                room.set({'geo': const Geo().toJson()});
              }),
            ],
          ),
        ),
      ],
    );
  }
}

/// 친구 부르기 창의 내용
class _Invite extends StatelessWidget {
  const _Invite(this.room, this.account, this.tell, this.onCall);
  final Room room;
  final Account account;
  final void Function(String) tell;
  final void Function(Friend) onCall;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([room, account]),
    builder: (context, _) {
      final here = {for (final p in room.people.values) p.user};
      // 친구에게 보낸 방은 같은 서버에 있어야 열린다
      final callable = room.server == account.server;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (callable)
            for (final f in account.friends)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Avatar(url: f.pic == null ? null : account.picUrl(f.pic!), size: 46, live: f.online, label: f.name),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            here.contains(f.id)
                                ? '지금 같이 보정하는 중'
                                : f.online
                                ? '접속 중'
                                : f.seen == null
                                ? f.id
                                : '${ago(f.seen!)} 접속',
                            style: const TextStyle(fontSize: 14, color: dim),
                          ),
                        ],
                      ),
                    ),
                    if (here.contains(f.id))
                      const Text('참여 중', style: TextStyle(fontSize: 15, color: dim))
                    else
                      Pill('부르기', () {
                        account.call(f.id, room.code);
                        Navigator.pop(context);
                        onCall(f);
                      }),
                  ],
                ),
              ),
          if (account.friends.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text('친구를 등록해 두면 여기서 바로 부를 수 있어요.', style: TextStyle(fontSize: 15, color: dim)),
            ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Friends(account))),
              child: const Padding(
                padding: EdgeInsets.fromLTRB(2, 12, 12, 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Ico(Ic.invite, size: 22),
                    SizedBox(width: 10),
                    Text('새 친구 등록하기', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
            decoration: BoxDecoration(color: ground, borderRadius: BorderRadius.circular(24)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('친구가 아니면 방 코드로', style: TextStyle(fontSize: 13, color: dim)),
                      const SizedBox(height: 2),
                      SelectableText(
                        '${room.code.substring(0, 4)} ${room.code.substring(4)}',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                Pill('링크 복사', () {
                  Clipboard.setData(ClipboardData(text: room.invite));
                  Navigator.pop(context);
                  tell('초대 링크를 복사했어요.');
                }, strong: false),
                const SizedBox(width: 6),
                Builder(
                  builder: (b) => Pill('보내기', () {
                    final box = b.findRenderObject()! as RenderBox;
                    SharePlus.instance.share(
                      ShareParams(text: 'Pairtone에서 같이 사진 보정하자!\n${room.invite}', sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size),
                    );
                  }, strong: false),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(6, 10, 6, 0),
            child: Text('링크나 코드를 받은 사람은 누구나 이 사진을 보고 고칠 수 있어요.', style: TextStyle(fontSize: 13, height: 1.4, color: dim)),
          ),
        ],
      );
    },
  );
}

/// 0의 위치부터 채워지는 슬라이더 막대
class _Track extends SliderTrackShape with BaseSliderTrackShape {
  const _Track(this.zero);
  final double zero;
  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final r = getPreferredRect(parentBox: parentBox, offset: offset, sliderTheme: sliderTheme);
    final z = r.left + r.width * zero;
    context.canvas
      ..drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), Paint()..color = sliderTheme.inactiveTrackColor!)
      ..drawRect(Rect.fromLTRB(math.min(z, thumbCenter.dx), r.top, math.max(z, thumbCenter.dx), r.bottom), Paint()..color = sliderTheme.activeTrackColor!);
  }
}
