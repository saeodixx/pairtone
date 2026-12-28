import 'package:flutter/material.dart';

import 'account.dart';
import 'login.dart';
import 'main.dart';
import 'room.dart';
import 'ui.dart';

/// 서버를 인터넷에 올린 뒤에는 --dart-define=SERVER=https://... 로 기본 주소를 넣는다.
const defaultServer = String.fromEnvironment('SERVER');

Uri? parseServer(String text) {
  var s = text.trim();
  if (s.isEmpty) return null;
  if (!s.contains('://')) s = 'http://$s';
  final u = Uri.tryParse(s);
  return u == null || u.host.isEmpty || !{'http', 'https'}.contains(u.scheme) ? null : Uri.parse(u.origin);
}

/// 처음 켰을 때 이름과 아이디를 정하는 화면
class Setup extends StatefulWidget {
  const Setup(this.account, {super.key});
  final Account account;
  @override
  State<Setup> createState() => _SetupState();
}

const _noServer = '서버 주소를 적어 주세요. 예: 192.168.0.5:4870';

class _SetupState extends State<Setup> {
  late final _name = TextEditingController(text: widget.account.name), _id = TextEditingController();
  late final _server = TextEditingController(text: defaultServer.isNotEmpty ? defaultServer : '${widget.account.server ?? ''}');
  String? _error;
  bool _busy = false;

  /// 로그인을 고르는 화면이 먼저다. 로그인했거나 그냥 시작하겠다고 하면 이름과 아이디를 묻는다.
  bool _choosing = loginWith.isNotEmpty;
  Ticket? _ticket;

  void _back() => setState(() {
    _choosing = true;
    _ticket = _error = null;
  });

  Future<void> _login(String via) async {
    final at = parseServer(_server.text);
    if (at == null) return setState(() => _error = _noServer);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final t = await logIn(this, widget.account, at, via);
      if (t == null || !mounted) return;
      _ticket = t;
      _choosing = false;
      if (_name.text.trim().isEmpty) _name.text = t.name.characters.take(16).toString();
    } on ServerException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _id.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final at = parseServer(_server.text), id = _id.text.trim().toLowerCase();
    if (_name.text.trim().isEmpty) return setState(() => _error = '친구에게 보일 이름을 적어 주세요.');
    if (!RegExp(r'^[a-z0-9][a-z0-9._]{1,18}[a-z0-9_]$').hasMatch(id)) return setState(() => _error = '아이디는 영어 소문자, 숫자, 점, 밑줄로 3~20자예요.');
    if (at == null) return setState(() => _error = _noServer);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await waking(context, widget.account.signUp(at, id, _name.text, ticket: _ticket));
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _choosing || loginWith.isEmpty,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy) _back();
    },
    child: Scaffold(body: _body()),
  );

  Widget _body() => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
          children: [
            const Align(alignment: Alignment.centerLeft, child: Logo(symbol: true, height: 76)),
            const SizedBox(height: 26),
            const Text('같이 만지는 사진', style: TextStyle(fontSize: 30, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -.8)),
            const SizedBox(height: 8),
            Text(
              _choosing
                  ? '로그인하면 폰을 바꿔도 친구 목록이 그대로예요.'
                  : _ticket != null
                  ? '로그인했어요. 이제 이름과 아이디를 정해요.'
                  : '친구가 찾을 수 있게 이름과 아이디를 정해요.',
              style: const TextStyle(fontSize: 16, height: 1.5, color: dim),
            ),
            const SizedBox(height: 28),
            if (!_choosing) ...[
              Field('이름', _name, key: const Key('name'), hint: '지우', max: 16),
              const SizedBox(height: 10),
              Field('아이디', _id, key: const Key('id'), hint: 'jiwoo.log', max: 20, type: TextInputType.visiblePassword, onSubmitted: (_) => _start()),
            ],
            if (defaultServer.isEmpty) ...[
              const SizedBox(height: 10),
              Field(
                '서버 주소',
                _server,
                key: const Key('server'),
                hint: '192.168.0.5:4870',
                type: TextInputType.url,
                onSubmitted: (_) => _choosing ? null : _start(),
              ),
            ],
            if (_choosing)
              for (final v in loginWith) Padding(padding: const EdgeInsets.only(top: 10), child: LoginButton(v, _busy ? null : () => _login(v))),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
                child: Text(_error!, style: const TextStyle(fontSize: 15, height: 1.4)),
              ),
            const SizedBox(height: 22),
            if (!_choosing) Pill(_busy ? '등록하는 중' : '시작하기', _busy ? null : _start, height: 56, wide: true),
            if (loginWith.isNotEmpty)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _busy
                    ? null
                    : (_choosing
                          ? () => setState(() {
                              _choosing = false;
                              _error = null;
                            })
                          : _back),
                child: Text(_choosing ? '로그인 없이 시작하기' : '다른 방법으로 시작하기', style: const TextStyle(fontSize: 15)),
              ),
          ],
        ),
      ),
    ),
  );
}
