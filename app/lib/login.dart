import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

import 'account.dart';
import 'main.dart';
import 'room.dart';
import 'ui.dart';

/// 화면에 보일 로그인. 카카오와 구글에 앱을 등록한 뒤 --dart-define=LOGIN=kakao,google 로 켠다.
/// 브라우저를 여는 코드가 안드로이드에만 있다.
List<String> loginWith = Platform.isAndroid
    ? [
        for (final v in const String.fromEnvironment('LOGIN').split(','))
          if (loginNames.containsKey(v)) v,
      ]
    : const [];

const loginNames = {'kakao': '카카오', 'google': 'Google'};

/// 카카오와 구글이 정한 색, 로고, 말을 그대로 쓴다.
class LoginButton extends StatelessWidget {
  const LoginButton(this.via, this.onTap, {super.key});
  final String via;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final kakao = via == 'kakao';
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: Material(
          color: kakao ? const Color(0xfffee500) : const Color(0xff131314),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: kakao ? BorderSide.none : const BorderSide(color: Color(0xff8e918f)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (kakao)
                    const CustomPaint(size: Size.square(20), painter: _Kakao())
                  else
                    Image.asset('assets/img/google.png', width: 20, height: 20, filterQuality: FilterQuality.medium, excludeFromSemantics: true),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      kakao ? '카카오 로그인' : 'Google로 계속하기',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: kakao ? const Color(0xd9000000) : const Color(0xffe3e3e3)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 카카오 개발자 사이트의 로그인 버튼에 있는 말풍선
class _Kakao extends CustomPainter {
  const _Kakao();
  static final _path = parseSvgPathData(
    'M68.001 16.5225C64.4222 16.5225 61.5225 19.0037 61.5225 22.0641C61.5225 24.0312 62.7219 25.7596 64.5292 26.7423L63.9181 29.2113C63.8954 29.285 63.9132 29.364 63.9619 29.4184C63.9975 29.457 64.0461 29.478 64.0931 29.478C64.1337 29.478 64.1742 29.464 64.2082 29.4341L66.834 27.5144C67.2117 27.5723 67.6007 27.6039 67.9994 27.6039C71.5767 27.6039 74.478 25.1226 74.478 22.0623C74.478 19.002 71.5783 16.5225 68.001 16.5225Z',
  );
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 13);
    c.translate(-61.5, -16.5);
    c.drawPath(_path, Paint()..color = const Color(0xff000000));
  }

  @override
  bool shouldRepaint(_) => false;
}

/// 로그인하고, 서버를 깨우느라 오래 걸리면 알린다. 처음 온 사람이면 아이디를 정할 때 쓸 표를 준다.
Future<Ticket?> logIn(State at, Account account, Uri server, String via) => account.login(server, via, wait: (f) => at.mounted ? waking(at.context, f) : f);

/// 내 프로필에서 쓰던 아이디에 로그인을 연결하는 자리
class LinkLogin extends StatefulWidget {
  const LinkLogin(this.account, {super.key});
  final Account account;
  @override
  State<LinkLogin> createState() => _LinkLoginState();
}

class _LinkLoginState extends State<LinkLogin> {
  String? _error;
  bool _busy = false;

  Future<void> _link(String via) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await logIn(this, widget.account, widget.account.server!, via);
    } on ServerException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.account.logins;
    const small = TextStyle(fontSize: 14, height: 1.5, color: dim);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            on.isEmpty ? '로그인을 연결하면 폰을 바꿔도 이 아이디로 들어올 수 있어요.' : '${on.map((v) => loginNames[v] ?? v).join(', ')} 로그인을 연결했어요. 폰을 바꿔도 이 아이디로 들어올 수 있어요.',
            style: small,
          ),
        ),
        for (final v in loginWith)
          if (!on.contains(v)) Padding(padding: const EdgeInsets.only(top: 10), child: LoginButton(v, _busy ? null : () => _link(v))),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
            child: Text(_error!, style: const TextStyle(fontSize: 15, height: 1.4)),
          ),
      ],
    );
  }
}
