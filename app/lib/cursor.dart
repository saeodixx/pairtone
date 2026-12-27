import 'package:flutter/material.dart';

import 'ui.dart';

/// 친구의 커서. 화살표 끝이 위젯의 왼쪽 위 모서리다.
class Pointer extends StatelessWidget {
  const Pointer({super.key, required this.name, required this.color, this.url});
  final String name;
  final Color color;
  final Uri? url;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 46,
    height: 50,
    child: Stack(
      children: [
        CustomPaint(size: const Size(18, 20), painter: _Arrow(color)),
        Positioned(
          left: 13,
          top: 17,
          child: Avatar(url: url, size: 32, ring: color, label: name),
        ),
      ],
    ),
  );
}

class _Arrow extends CustomPainter {
  _Arrow(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(s.width * .95, s.height * .42)
      ..lineTo(s.width * .45, s.height * .52)
      ..lineTo(s.width * .25, s.height)
      ..close();
    c.drawPath(p, Paint()..color = color);
    c.drawPath(
      p,
      Paint()
        ..color = const Color(0xff0b0b0c)
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Arrow o) => o.color != color;
}
