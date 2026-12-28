import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'account.dart';
import 'album.dart';
import 'home.dart';
import 'login.dart';
import 'main.dart';
import 'render.dart';
import 'room.dart';
import 'edits.dart';
import 'ui.dart';

class Friends extends StatefulWidget {
  const Friends(this.account, {super.key});
  final Account account;
  @override
  State<Friends> createState() => _FriendsState();
}

class _FriendsState extends State<Friends> {
  Account get account => widget.account;
  final _id = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Uri? _pic(String? p) => p == null ? null : account.picUrl(p);

  void _add() {
    final v = _id.text.trim();
    if (v.isEmpty) return;
    account.add(v);
    _id.clear();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> _call(Friend f) async {
    setState(() => _busy = true);
    await newRoom(context, account, friend: f);
    if (mounted) setState(() => _busy = false);
  }

  void _more(Friend f) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => FriendPage(account, f)));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account,
    builder: (context, _) => Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                SizedBox(
                  height: 60,
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      IcoButton(Ic.back, '뒤로', () => Navigator.pop(context)),
                      const SizedBox(width: 4),
                      const Text('친구', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      Field(
                        '친구 아이디로 등록',
                        _id,
                        key: const Key('friend'),
                        max: 21,
                        type: TextInputType.visiblePassword,
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _add(),
                        trailing: Pill('등록', _id.text.trim().isEmpty ? null : _add, height: 42),
                      ),
                      const SizedBox(height: 14),
                      _row(
                        account.name,
                        '내 아이디 ${account.id}',
                        _pic(account.pic),
                        ring: ink,
                        onTap: _me,
                        trailing: [
                          TextButton(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: account.id));
                              say(context, '아이디를 복사했어요.');
                            },
                            child: const Text('아이디 복사', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      for (final c in account.calls) CallCard(account, c),
                      if (account.requests.isNotEmpty) _title('받은 요청 ${account.requests.length}'),
                      for (final f in account.requests)
                        _row(
                          f.name,
                          f.id,
                          _pic(f.pic),
                          trailing: [
                            TextButton(
                              onPressed: () => account.reject(f.id),
                              child: const Text('거절', style: TextStyle(fontSize: 15, color: dim)),
                            ),
                            Pill('수락', () => account.accept(f.id)),
                          ],
                        ),
                      if (account.friends.isNotEmpty) _title('내 친구 ${account.friends.length}'),
                      for (final f in account.friends)
                        _row(
                          f.name,
                          f.id,
                          _pic(f.pic),
                          live: f.online,
                          onTap: () => _more(f),
                          trailing: [Pill('부르기', _busy ? null : () => _call(f), strong: false)],
                        ),
                      if (account.friends.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 56, 20, 0),
                          child: Text(
                            account.online ? '아직 등록한 친구가 없어요.\n친구에게 내 아이디를 알려 주거나\n친구의 아이디를 위에 적어 주세요.' : '서버에 연결하는 중이에요.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 15, height: 1.6, color: dim),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _title(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 0, 6),
    child: Text(t, style: const TextStyle(fontSize: 14, color: dim)),
  );

  Widget _row(String name, String sub, Uri? pic, {bool live = false, Color? ring, VoidCallback? onTap, List<Widget> trailing = const []}) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(20),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Avatar(url: pic, size: 48, live: live, ring: ring, label: live ? '$name, 접속 중' : name),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 1),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: dim),
                ),
              ],
            ),
          ),
          ...trailing,
        ],
      ),
    ),
  );

  Future<void> _me() => showPanel<void>(context, '내 프로필', (_) => [_Profile(account)]);
}

class _Profile extends StatefulWidget {
  const _Profile(this.account);
  final Account account;
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  Account get account => widget.account;
  late final _name = TextEditingController(text: account.name);
  String? _note;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _photo() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (f == null) return;
      setState(() => _busy = true);
      final src = await Room.decode(await f.readAsBytes());
      final w = src.width, h = src.height, s = w < h ? w : h;
      final jpg = await thumbnail(src, Edits()..geo = Geo(crop: Rect.fromLTWH((w - s) / 2 / w, (h - s) / 2 / h, s / w, s / h)), edge: 384);
      src.dispose();
      await account.setPic(jpg);
      _note = null;
    } on ServerException catch (e) {
      _note = e.message;
    } on PlatformException {
      _note = '사진첩을 열지 못했어요.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('이 기기에서 나갈까요?'),
        content: Text(
          account.logins.isEmpty
              ? '비밀번호가 없어서, 나가면 ${account.id} 아이디로 다시 들어올 수 없어요. 친구 목록도 새로 만들어야 해요.'
              : '${account.logins.map((v) => loginNames[v] ?? v).join(', ')} 로그인으로 ${account.id} 아이디에 다시 들어올 수 있어요.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('나가기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await account.leave();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account,
    builder: (_, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Avatar(url: account.pic == null ? null : account.picUrl(account.pic!), size: 96, ring: ink, label: '내 프로필 사진'),
        ),
        const SizedBox(height: 12),
        Center(child: Pill(_busy ? '올리는 중' : '사진 바꾸기', _busy ? null : _photo, strong: false)),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_note!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
          ),
        const SizedBox(height: 20),
        Field(
          '이름',
          _name,
          bg: raised,
          max: 16,
          trailing: Pill('바꾸기', () {
            if (_name.text.trim().isEmpty) return;
            account.rename(_name.text.trim());
            Navigator.pop(context);
          }, height: 42),
        ),
        if (loginWith.isNotEmpty) ...[const SizedBox(height: 18), LinkLogin(account)],
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 16, 6, 4),
          child: Text('아이디 ${account.id}\n서버 ${account.server}', style: const TextStyle(fontSize: 14, height: 1.6, color: dim)),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _leave,
            child: const Text('이 기기에서 나가기', style: TextStyle(fontSize: 15)),
          ),
        ),
      ],
    ),
  );
}
