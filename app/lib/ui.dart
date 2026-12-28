import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

import 'main.dart';
import 'room.dart';

/// 24x24 선 그림
abstract final class Ic {
  static const eye = 'M2.5 12s3.5-6.5 9.5-6.5 9.5 6.5 9.5 6.5-3.5 6.5-9.5 6.5-9.5-6.5-9.5-6.5M9 12a3 3 0 1 0 6 0a3 3 0 1 0-6 0';
  static const eyeOff =
      '$eye'
      'M4 4l16 16';
  static const back = 'M15 5l-7 7 7 7',
      close = 'M6 6l12 12M18 6L6 18',
      undo = 'M8 5L4 9l4 4M4 9h10a5 5 0 0 1 0 10h-3',
      redo = 'M16 5l4 4-4 4M20 9H10a5 5 0 0 0 0 10h3',
      invite = 'M6.5 8a3.5 3.5 0 1 0 7 0a3.5 3.5 0 1 0-7 0M3.5 20c.6-4 3-6 6.5-6s5.9 2 6.5 6M19 6v6M16 9h6',
      people = 'M5.5 8a3.5 3.5 0 1 0 7 0a3.5 3.5 0 1 0-7 0M2.5 20c.6-4 3-6 6.5-6s5.9 2 6.5 6M15.5 4.8a3.5 3.5 0 0 1 0 6.4M17.5 14.5c2.3.7 3.6 2.5 4 5.5',
      plus = 'M12 5v14M5 12h14',
      link = 'M10 14a4 4 0 0 0 5.7 0l3-3A4 4 0 0 0 13 5.3l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3A4 4 0 0 0 11 18.7l1-1',
      turn = 'M19 12a7 7 0 1 1-2.5-5.4M19 3v4.5h-4.5',
      flip = 'M12 4v16M9 7L4 17h5zM15 7l5 10h-5z',
      reset = 'M4 9V5h4M20 9V5h-4M4 15v4h4M20 15v4h-4',
      split = 'M9 7l-5 5 5 5M15 7l5 5-5 5',
      save = 'M12 4v11M7 10.5l5 5 5-5M5 20h14',
      photo = 'M4 5h16v14H4zM4 16l5-5 4 4 2.5-2.5L20 17M14.5 9.5h.01',
      check = 'M5 12.5l4.5 4.5L19 7.5',
      history = 'M4 12a8 8 0 1 0 2.6-5.9M4 4v4.5h4.5M12 8v4.500l3 1.800',
      tune = 'M4 8h9M17 8h3M4 16h3M11 16h9M13 8a2 2 0 1 0 4 0a2 2 0 1 0-4 0M7 16a2 2 0 1 0 4 0a2 2 0 1 0-4 0',
      send = 'M12 15V4M8 8l4-4 4 4M5 13v7h14v-7',
      right = 'M9 5l7 7-7 7';
}

class Ico extends StatelessWidget {
  const Ico(this.d, {super.key, this.size = 24, this.color = ink, this.weight = 1.7});
  final String d;
  final double size, weight;
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _IcoPaint(d, color, weight));
}

class _IcoPaint extends CustomPainter {
  _IcoPaint(this.d, this.color, this.weight);
  final String d;
  final Color color;
  final double weight;
  static final _cache = <String, Path>{};
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 24);
    c.drawPath(
      _cache[d] ??= parseSvgPathData(d),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = weight,
    );
  }

  @override
  bool shouldRepaint(_IcoPaint o) => o.d != d || o.color != color || o.weight != weight;
}

class IcoButton extends StatelessWidget {
  const IcoButton(this.d, this.label, this.onTap, {super.key, this.bg, this.size = 48});
  final String d, label;
  final VoidCallback? onTap;
  final Color? bg;
  final double size;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: bg ?? Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: size,
            child: Center(child: Ico(d, color: onTap == null ? const Color(0xff5c5c60) : ink)),
          ),
        ),
      ),
    ),
  );
}

/// 둥근 알약 버튼. [strong]이면 흰색.
class Pill extends StatelessWidget {
  const Pill(this.label, this.onTap, {super.key, this.strong = true, this.icon, this.height = 44, this.wide = false, this.bg});
  final String label;
  final VoidCallback? onTap;
  final bool strong, wide;
  final String? icon;
  final double height;
  final Color? bg;
  @override
  Widget build(BuildContext context) {
    final off = onTap == null, fg = off ? dim : (strong ? night : ink);
    final face = Row(
      mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Ico(icon!, size: 20, color: fg), const SizedBox(width: 8)],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: fg, fontSize: height > 50 ? 16 : 15, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      enabled: !off,
      child: Material(
        color: off ? raised : (strong ? ink : (bg ?? raised)),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: height,
            padding: EdgeInsets.symmetric(horizontal: height > 50 ? 22 : 17),
            alignment: wide ? Alignment.center : null,
            child: face,
          ),
        ),
      ),
    );
  }
}

/// 프로필 사진. 없으면 기본 사람 모양.
class Avatar extends StatelessWidget {
  const Avatar({super.key, this.url, this.size = 44, this.ring, this.live = false, this.label});
  final Uri? url;
  final double size;
  final Color? ring;
  final bool live;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final edge = ring == null ? 0.0 : math.max(2.0, size * .06);
    const blank = CustomPaint(painter: _Someone());
    final dot = math.max(13.0, size * .19), corner = math.max(0.0, size * .146 - dot / 2); // 사진이 커도 점이 테두리에 걸치게
    return Semantics(
      label: label,
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: ring ?? Colors.transparent),
              child: Padding(
                padding: EdgeInsets.all(edge),
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: ring == null ? Colors.transparent : ground),
                  child: Padding(
                    padding: EdgeInsets.all(edge * .8),
                    child: ClipOval(
                      child: url == null
                          ? blank
                          : Image.network(
                              '$url',
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) => blank,
                              loadingBuilder: (_, w, p) => p == null ? w : blank,
                            ),
                    ),
                  ),
                ),
              ),
            ),
            if (live)
              Positioned(
                right: corner,
                bottom: corner,
                child: Container(
                  width: dot,
                  height: dot,
                  decoration: BoxDecoration(
                    color: ink,
                    shape: BoxShape.circle,
                    border: Border.all(color: ground, width: 2.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Someone extends CustomPainter {
  const _Someone();
  static final _body = parseSvgPathData('M7.5 48c.8-11.5 7.2-17 16.5-17s15.7 5.5 16.5 17z');
  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xff55555a));
    c.scale(s.width / 48);
    final p = Paint()..color = const Color(0xffb9b9be);
    c.drawCircle(const Offset(24, 19), 8.5, p);
    c.drawPath(_body, p);
  }

  @override
  bool shouldRepaint(_) => false;
}

class Logo extends StatelessWidget {
  const Logo({super.key, this.height = 44, this.symbol = false});
  final double height;
  final bool symbol;
  @override
  Widget build(BuildContext context) =>
      Image.asset(symbol ? 'assets/img/symbol.png' : 'assets/img/logo.png', height: height, semanticLabel: 'Pairtone', filterQuality: FilterQuality.medium);
}

/// 아래에서 올라오는 창
Future<T?> showPanel<T>(BuildContext context, String title, List<Widget> Function(BuildContext) children) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  builder: (c) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(c).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 14),
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xff5c5c60), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5)),
                ),
                IcoButton(Ic.close, '닫기', () => Navigator.pop(c), bg: raised, size: 44),
              ],
            ),
            const SizedBox(height: 14),
            ...children(c),
          ],
        ),
      ),
    ),
  ),
);

/// 뒤로 가기와 제목이 있는 화면
class SubPage extends StatelessWidget {
  const SubPage(this.title, {super.key, required this.child, this.close = false});
  final String title;
  final Widget child;
  final bool close;
  @override
  Widget build(BuildContext context) => Scaffold(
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
                    IcoButton(close ? Ic.close : Ic.back, close ? '닫기' : '뒤로', () => Navigator.pop(context)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 사진 위에 잠깐 뜨는 소식
class Notice extends StatelessWidget {
  const Notice({super.key, this.url, this.ring, required this.name, required this.title, required this.body, this.action});
  final Uri? url;
  final Color? ring;
  final String name, title, body;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 440),
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(color: const Color(0xf51c1c1e), borderRadius: BorderRadius.circular(24)),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Avatar(url: url, size: 46, ring: ring, label: name),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(body, style: const TextStyle(fontSize: 14, height: 1.35, color: dim)),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    ),
  );
}

class Field extends StatelessWidget {
  const Field(
    this.label,
    this.controller, {
    super.key,
    this.hint,
    this.onSubmitted,
    this.onChanged,
    this.type,
    this.trailing,
    this.max,
    this.bg = panel,
    this.autofocus = false,
  });
  final String label;
  final String? hint;
  final TextEditingController controller;
  final ValueChanged<String>? onSubmitted, onChanged;
  final TextInputType? type;
  final Widget? trailing;
  final int? max;
  final Color bg;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autocorrect: type == null,
    enableSuggestions: type == null,
    keyboardType: type,
    maxLength: max,
    autofocus: autofocus,
    onSubmitted: onSubmitted,
    onChanged: onChanged,
    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      counterText: '',
      filled: true,
      fillColor: bg,
      labelStyle: const TextStyle(color: dim),
      floatingLabelStyle: const TextStyle(color: dim),
      hintStyle: const TextStyle(color: Color(0xff7c7c82)),
      contentPadding: const EdgeInsets.fromLTRB(22, 14, 12, 14),
      suffixIcon: trailing == null ? null : Padding(padding: const EdgeInsets.only(right: 7), child: trailing),
      suffixIconConstraints: const BoxConstraints(),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: const BorderSide(color: Color(0xff77777c), width: 1.5),
      ),
    ),
  );
}

void say(BuildContext context, String m) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// 무료 서버는 쉬다가 깨어나는 데 1분쯤 걸린다. 오래 걸리면 고장이 아니라고 알려 준다
Future<T> waking<T>(BuildContext context, Future<T> work) async {
  final bar = ScaffoldMessenger.of(context);
  final slow = Timer(
    const Duration(seconds: 4),
    () => bar
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('쉬던 서버를 깨우는 중이에요. 1분쯤 걸려요.'), duration: wakeLimit)),
  );
  try {
    return await work;
  } finally {
    if (slow.isActive) {
      slow.cancel();
    } else if (bar.mounted) {
      bar.hideCurrentSnackBar();
    }
  }
}
