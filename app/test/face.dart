import 'dart:math' as math;

/// 테스트용 얼굴 윤곽 133점. 앱이 서버와 주고받는 순서와 같다. 가운데 (.5, .42), 폭 .4 (정사각 사진 기준)
List<double> fakeFace({double cx = .5, double cy = .42, double w = .4}) {
  final out = <double>[];
  void p(double x, double y) => out.addAll([cx + x * w, cy + y * w]);
  void arc(int n, double x, double y, double rx, double ry, {double from = -math.pi / 2, double sweep = 2 * math.pi, bool closed = true}) {
    for (var i = 0; i < n; i++) {
      final a = from + sweep * i / (closed ? n : n - 1);
      p(x + rx * math.cos(a), y + ry * math.sin(a));
    }
  }

  void row(int n, double x0, double x1, double y, double bow) {
    for (var i = 0; i < n; i++) {
      final t = i / (n - 1);
      p(x0 + (x1 - x0) * t, y + bow * math.sin(math.pi * t));
    }
  }

  arc(36, 0, .25, .5, .68);
  for (final s in [-1.0, 1.0]) {
    row(5, s * .36, s * .10, -.14, -.05);
    row(5, s * .36, s * .10, -.11, -.05);
  }
  arc(16, -.22, 0, .10, .045);
  arc(16, .22, 0, .10, .045);
  row(11, -.18, .18, .56, -.05);
  row(9, -.16, .16, .57, .0);
  row(9, .16, -.16, .57, .01);
  row(9, .18, -.18, .57, .09);
  p(0, .02);
  p(0, .28);
  p(-.12, .36);
  p(0, .38);
  p(.12, .36);
  p(-.28, .26);
  p(.28, .26);
  return out;
}
