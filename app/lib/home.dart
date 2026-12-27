import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'account.dart';
import 'cursor.dart';
import 'editor.dart';
import 'friends.dart';
import 'main.dart';
import 'render.dart';
import 'retouch.dart';
import 'room.dart';
import 'ui.dart';

/// 보정 방을 열고, 나오거나 앱이 뒤로 갈 때 홈에 남길 기록을 만든다.
Future<void> openRoom(BuildContext context, Account account, Uri server, String code, {bool pick = false}) async {
  final room = Room(server, code, account.name, token: account.token, finder: findFace);
  account.answered(code);
  FocusManager.instance.primaryFocus?.unfocus();
  Future<void> note() async {
    try {
      if (room.image == null) return;
      final before = account.recents.where((r) => r.code == code).firstOrNull?.people ?? const [];
      final met = [for (final p in room.met.values) (name: p.name, pic: p.pic)];
      final now = Recent('$server', code, DateTime.now(), [...met, ...before.where((b) => !met.any((m) => m.name == b.name))]);
      await account.remember(now, await thumbnail(room.image!, room.edits, fx: room.fx));
    } catch (e) {
      debugPrint('기록을 남기지 못함: $e');
    }
  }

  // 보정하다 앱을 바로 꺼도 홈에 남게, 화면에서 벗어나는 순간에도 적어 둔다
  final away = AppLifecycleListener(onInactive: note);
  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Editor(room, account, pick: pick)));
  away.dispose();
  await note();
  // 화면이 닫히는 동안에는 아직 사진을 그리고 있다
  Timer(const Duration(milliseconds: 600), room.dispose);
}

/// 새 방을 만들어 사진 고르기로 바로 간다. [friend]가 있으면 그 친구를 부른다.
Future<void> newRoom(BuildContext context, Account account, {Friend? friend}) async {
  try {
    final code = await createRoom(account.server!);
    if (friend != null) account.call(friend.id, code);
    if (context.mounted) await openRoom(context, account, account.server!, code, pick: true);
  } on ServerException catch (e) {
    if (context.mounted) say(context, e.message);
  }
}

class Home extends StatefulWidget {
  const Home(this.account, {super.key});
  final Account account;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  Account get account => widget.account;
  late final StreamSubscription<String> _said = account.said.stream.listen((m) {
    if (mounted) say(context, m);
  });
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _said;
  }

  @override
  void dispose() {
    _said.cancel();
    super.dispose();
  }

  Future<void> _new() async {
    setState(() => _busy = true);
    await newRoom(context, account);
    if (mounted) setState(() => _busy = false);
  }

  void _open(Recent r) => openRoom(context, account, Uri.parse(r.server), r.code);

  Future<void> _join() async {
    final found = await showPanel<(Uri, String)>(context, '방에 들어가기', (_) => [_Join(account)]);
    if (found != null && mounted) await openRoom(context, account, found.$1, found.$2);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              _top(),
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final c in account.calls.take(2)) CallCard(account, c),
                            Expanded(
                              child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 280), child: _hero()),
                            ),
                            if (account.recents.length > 1) ..._recent(),
                            const SizedBox(height: 18),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Row(
                  children: [
                    Expanded(child: Pill(_busy ? '방 만드는 중' : '새 사진 보정하기', _busy ? null : _new, icon: Ic.plus, height: 58, wide: true)),
                    const SizedBox(width: 10),
                    IcoButton(Ic.link, '링크나 코드로 들어가기', _join, bg: raised, size: 58),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _top() {
    final news = account.requests.length + account.calls.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 8, 10),
      child: Row(
        children: [
          const Logo(height: 34),
          const Spacer(),
          Stack(
            children: [
              IcoButton(
                Ic.people,
                news > 0 ? '친구, 새 소식 $news개' : '친구',
                () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Friends(account))),
              ),
              if (news > 0)
                Positioned(
                  right: 9,
                  top: 8,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: ink,
                      shape: BoxShape.circle,
                      border: Border.all(color: ground, width: 2),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// 가릴 때는 아주 작게 읽어 뭉갠다. 색만 남고 누구인지는 알 수 없다.
  Widget _photo(Recent r) {
    final f = account.thumb(r), show = account.showPhotos;
    if (f == null) return const ColoredBox(color: panel);
    final photo = Image.file(
      f,
      key: ValueKey(show),
      fit: BoxFit.cover,
      cacheWidth: show ? null : 6,
      errorBuilder: (_, _, _) => const ColoredBox(color: panel),
    );
    return show
        ? photo
        : ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24, tileMode: TileMode.clamp),
            child: photo,
          );
  }

  /// 내일까지면 흰색으로 눈에 띄게
  Widget _left(Recent r, double size) => Text(
    vanishes(r.until),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: size, color: daysLeft(r.until) <= 1 ? ink : dim),
  );

  Uri? _face(Recent r, String? pic) => pic == null ? null : account.picUrl(pic, Uri.parse(r.server));

  Widget _hero() {
    final r = account.recents.firstOrNull;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 사진 크기가 화면 높이를 늘리지 않게 자리만 채운다
          Positioned.fill(child: r != null ? _photo(r) : const _Still()),
          if (r != null)
            Positioned(
              top: 10,
              right: 10,
              child: IcoButton(
                account.showPhotos ? Ic.eye : Ic.eyeOff,
                account.showPhotos ? '사진 가리기' : '사진 보이기',
                account.togglePhotos,
                bg: const Color(0xf01c1c1e),
              ),
            ),
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              decoration: BoxDecoration(color: const Color(0xf01c1c1e), borderRadius: BorderRadius.circular(22)),
              child: r == null
                  ? const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('한 사진을 친구와 동시에', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                        SizedBox(height: 3),
                        Text('같이 보정한 사진은 여기에 모여요', style: TextStyle(fontSize: 14, color: dim)),
                      ],
                    )
                  : Row(
                      children: [
                        for (final p in r.people.take(2))
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Avatar(url: _face(r, p.pic), size: 38, label: p.name),
                          ),
                        if (r.people.isNotEmpty) const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.people.isEmpty ? '혼자 보정하던 사진' : '${withJosa(r.people.map((p) => p.name).take(2).join(', '), '과', '와')} 보정 중',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text(ago(r.at), style: const TextStyle(fontSize: 14, color: dim)),
                              _left(r, 14),
                            ],
                          ),
                        ),
                        Pill('이어서', () => _open(r)),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _recent() => [
    const Padding(
      padding: EdgeInsets.fromLTRB(2, 20, 0, 12),
      child: Text('같이 보정한 사진', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
    ),
    SizedBox(
      height: 124 + MediaQuery.textScalerOf(context).scale(20),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final r in account.recents.skip(1))
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Semantics(
                button: true,
                child: GestureDetector(
                  onTap: () => _open(r),
                  child: SizedBox(
                    width: 114,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 114,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _photo(r),
                                if (r.people.isNotEmpty)
                                  Positioned(
                                    left: 7,
                                    bottom: 7,
                                    child: Avatar(url: _face(r, r.people.first.pic), size: 28, ring: ground, label: r.people.first.name),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        _left(r, 13),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  ];
}

/// 아직 사진이 없을 때의 그림
class _Still extends StatelessWidget {
  const _Still();
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset('assets/img/still.jpg', fit: BoxFit.cover),
        Align(
          alignment: const Alignment(-.62, -.02),
          child: Pointer(name: '', color: friendColors.first),
        ),
        const Align(
          alignment: Alignment(.78, .34),
          child: Pointer(name: '', color: ink),
        ),
      ],
    ),
  );
}

class _Join extends StatefulWidget {
  const _Join(this.account);
  final Account account;
  @override
  State<_Join> createState() => _JoinState();
}

class _JoinState extends State<_Join> {
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _go() {
    final r = parseInvite(_code.text, widget.account.server);
    if (r == null) return setState(() => _error = '초대 링크를 그대로 붙여넣거나 코드 8자리를 적어 주세요.');
    Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field('초대 링크나 방 코드', _code, key: const Key('code'), bg: raised, autofocus: true, type: TextInputType.visiblePassword, onSubmitted: (_) => _go()),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
          child: Text(_error!, style: const TextStyle(fontSize: 15)),
        ),
      const SizedBox(height: 14),
      Pill('들어가기', _go, height: 56, wide: true),
    ],
  );
}

/// 친구가 부른 방
class CallCard extends StatelessWidget {
  const CallCard(this.account, this.from, {super.key});
  final Account account;
  final Friend from;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
    decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(24)),
    child: Row(
      children: [
        Avatar(url: from.pic == null ? null : account.picUrl(from.pic!), size: 46, label: from.name),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${withJosa(from.name, '이', '가')} 불러요', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              const Text('사진 같이 보정해요', style: TextStyle(fontSize: 14, color: dim)),
            ],
          ),
        ),
        Pill('들어가기', () => openRoom(context, account, account.server!, from.room!)),
      ],
    ),
  );
}

/// 받침에 맞는 조사를 붙인다. 한글이 아니면 뒤쪽을 쓴다.
String withJosa(String word, String closed, String open) {
  final c = word.isEmpty ? 0 : word.codeUnitAt(word.length - 1);
  return word + (c >= 0xac00 && c <= 0xd7a3 && (c - 0xac00) % 28 != 0 ? closed : open);
}
