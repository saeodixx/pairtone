import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

import 'cursor.dart';
import 'edits.dart';
import 'main.dart';
import 'react.dart';
import 'render.dart';
import 'retouch.dart';
import 'room.dart';
import 'touch.dart';
import 'ui.dart';

/// 사진, 친구 커서, 자르기 틀
class Stage extends StatefulWidget {
  const Stage({
    super.key,
    required this.room,
    required this.renderer,
    required this.cropping,
    required this.ratio,
    required this.plain,
    this.split = false,
    this.guide,
    this.brush,
    this.showBrush = false,
    this.onFull,
    this.onSpot,
  });
  final Room room;
  final Renderer renderer;
  final bool cropping, plain;

  /// AI 보정 전과 후를 반씩 보여 준다
  final bool split;

  /// 원래 윤곽을 그려 줄 얼굴 부분
  final String? guide;
  final double? ratio;

  /// 터치 보정 중이면 도구 이름, 크기와 세기(1..100)
  final ({String tool, double size, int strength})? brush;

  /// 크기를 고르는 동안 가운데에 붓 크기를 보여 준다
  final bool showBrush;

  /// 획이 한도까지 찼을 때
  final VoidCallback? onFull;

  /// 있으면 붓은 쉬고, 톡 누른 자리(자르기 전 사진 기준 0..1)를 알려 준다
  final void Function(Offset)? onSpot;
  @override
  State<Stage> createState() => _StageState();
}

class _StageState extends State<Stage> {
  final _view = TransformationController();
  final _now = _Drawn(), _was = _Drawn();
  double _cut = .5;
  Offset _handle = Offset.zero; // 잡은 모서리 (-1, 0, 1). (0, 0)이면 전체 이동
  Offset _grab = Offset.zero;
  Rect _start = fullCrop;

  // 터치 보정: 두 손가락이면 확대, 한 손가락이면 긋기
  final _fingers = <int>{};
  final _tip = ValueNotifier<Offset?>(null); // 붓이 닿은 화면 위 자리
  Offset? _down;
  List<(String, Touch)> _stroke = [];
  bool _drew = false;

  // 이모지: 움직이지 않고 뗀 한 손가락만 누른 것으로 친다
  final _taps = <int>{};
  Offset? _spot;

  Room get room => widget.room;
  Geo get geo => room.edits.geo;
  Rect get shown => widget.cropping ? fullCrop : geo.crop;

  @override
  void didUpdateWidget(Stage old) {
    super.didUpdateWidget(old);
    if (old.cropping != widget.cropping) _view.value = Matrix4.identity();
  }

  @override
  void dispose() {
    _now.dispose();
    _was.dispose();
    _view.dispose();
    _tip.dispose();
    super.dispose();
  }

  Offset _place(Offset local, Size size) {
    final s = shown;
    return Offset(s.left + local.dx / size.width * s.width, s.top + local.dy / size.height * s.height);
  }

  void _cursor(Offset local, Size size) => room.cursor(_place(local, size));

  void _spotDown(PointerDownEvent e) {
    _taps.add(e.pointer);
    _spot = _taps.length == 1 ? e.localPosition : null;
  }

  void _spotMove(PointerMoveEvent e) {
    if (_spot != null && (e.localPosition - _spot!).distance * _view.value.getMaxScaleOnAxis() > 14) _spot = null;
  }

  void _spotUp(PointerEvent e, Size size) {
    _taps.remove(e.pointer);
    final at = _spot;
    _spot = null;
    if (at != null) widget.onSpot?.call(_place(at, size));
  }

  /// 붓 반지름(화면 px). 확대하면 사진에서는 그만큼 작아진다.
  double get _radius => 7 + widget.brush!.size * .5;

  Offset _toPhoto(Offset local, Size size) {
    final s = shown, src = Size(room.image!.width.toDouble(), room.image!.height.toDouble());
    return geo.find(Offset(s.left + local.dx / size.width * s.width, s.top + local.dy / size.height * s.height), src);
  }

  void _touchDown(PointerDownEvent e, Size size) {
    _fingers.add(e.pointer);
    if (_fingers.length > 1) return _touchCancel();
    _down = e.localPosition;
    _tip.value = e.localPosition;
  }

  /// 두 번째 손가락이 닿으면 긋던 것을 없던 일로 하고 확대로 넘긴다
  void _touchCancel() {
    _down = null;
    _tip.value = null;
    if (_drew) {
      room.change({for (final (k, _) in _stroke) k: false});
      room.commit();
      room.hold(null);
    }
    _stroke = [];
    _drew = false;
  }

  void _touchMove(PointerMoveEvent e, Size size) {
    if (_down == null || _fingers.length > 1) return;
    _tip.value = e.localPosition;
    final gap = (e.localPosition - _down!).distance * _view.value.getMaxScaleOnAxis();
    if (!_drew && gap < 3) return;
    // 점이 너무 촘촘하면 획만 길어진다
    if (_drew && gap < math.max(2, _radius * .18)) return;
    if (!_drew) _dab(_down!, size);
    _dab(e.localPosition, size);
    _down = e.localPosition;
  }

  void _touchUp(PointerEvent e, Size size) {
    _fingers.remove(e.pointer);
    if (_down == null) return;
    if (!_drew && widget.brush != null && widget.brush!.tool != 'push') _dab(_down!, size);
    _down = null;
    _tip.value = null;
    _stroke = [];
    if (_drew) {
      _drew = false;
      room.commit();
      room.hold(null);
    }
  }

  void _dab(Offset local, Size size) {
    final fx = room.fx, b = widget.brush!, e = room.edits;
    if (fx == null) return;
    final src = fx.size, full = _stroke.isEmpty || _stroke.first.$2.length >= (b.tool == 'heal' ? 12 : Touch.most);
    if (full) {
      if (e.touches.length + 2 > Touch.limit) {
        _down = null;
        return widget.onFull?.call();
      }
      final k = geo.output(src).width / shown.width * geo.crop.width / size.width / _view.value.getMaxScaleOnAxis();
      final r = double.parse((_radius * k / src.longestSide).clamp(.003, .3).toStringAsFixed(4));
      final last = _stroke.isEmpty ? null : _stroke.first.$2.at;
      final key = touchKey(e.touches.keys);
      final keep = last == null ? <double>[] : last.sublist(last.length - 2); // 긴 획은 끊긴 자리부터 잇는다
      _stroke = [
        (key, Touch(b.tool, r, b.strength, keep)),
        if (b.tool == 'erase' && e.touches.values.any((t) => t.tool == 'push')) (touchKey([...e.touches.keys, key]), Touch('back', r, b.strength, const [])),
      ];
      if (!_drew) room.hold('touch');
      _drew = true;
    }
    final (above, below) = fx.under(_toPhoto(local, size), e);
    List<double> add(List<double> l, Offset p) => [
      ...l,
      for (final v in [p.dx, p.dy]) double.parse(v.clamp(-.9, 1.9).toStringAsFixed(4)),
    ];
    _stroke = [
      for (final (k, t) in _stroke)
        () {
          final at = add(t.at, t.moves ? above : below);
          return (k, Touch(t.tool, t.size, t.strength, at, t.tool == 'heal' ? fx.touch.patch(at, t.size) : null));
        }(),
    ];
    room.change({for (final (k, t) in _stroke) k: t.toJson()});
  }

  void _cropStart(Offset p, Size size) {
    final r = geo.crop, l = r.left * size.width, t = r.top * size.height, rr = r.right * size.width, b = r.bottom * size.height;
    double side(double v, double a, double z) => (v - a).abs() < 30 && (v - a).abs() <= (v - z).abs() ? -1 : ((v - z).abs() < 30 ? 1 : 0);
    var h = Offset(side(p.dx, l, rr), side(p.dy, t, b));
    if (widget.ratio != null && (h.dx == 0) != (h.dy == 0)) h = Offset.zero; // 비율 고정이면 모서리로만 조절
    _handle = h;
    _grab = Offset(p.dx / size.width, p.dy / size.height);
    _start = r;
    room.hold('geo');
  }

  void _cropMove(Offset p, Size size) {
    const least = .05;
    final d = Offset(p.dx / size.width, p.dy / size.height) - _grab, s = _start;
    Rect r;
    if (_handle == Offset.zero) {
      r = Rect.fromLTWH((s.left + d.dx).clamp(0.0, 1 - s.width), (s.top + d.dy).clamp(0.0, 1 - s.height), s.width, s.height);
    } else {
      var l = s.left, t = s.top, rr = s.right, b = s.bottom;
      if (_handle.dx < 0) l = (l + d.dx).clamp(0.0, rr - least);
      if (_handle.dx > 0) rr = (rr + d.dx).clamp(l + least, 1.0);
      if (_handle.dy < 0) t = (t + d.dy).clamp(0.0, b - least);
      if (_handle.dy > 0) b = (b + d.dy).clamp(t + least, 1.0);
      if (widget.ratio != null) {
        final k = widget.ratio! / size.aspectRatio; // 0..1 좌표에서의 가로/세로
        final maxW = _handle.dx < 0 ? rr : 1 - l, maxH = _handle.dy < 0 ? b : 1 - t;
        final w = [rr - l, maxW, maxH * k].reduce(math.min), h = w / k;
        if (_handle.dx < 0) {
          l = rr - w;
        } else {
          rr = l + w;
        }
        if (_handle.dy < 0) {
          t = b - h;
        } else {
          b = t + h;
        }
      }
      r = Rect.fromLTRB(math.max(0, l), math.max(0, t), math.min(1, rr), math.min(1, b));
    }
    room.change({'geo': geo.copyWith(crop: r).toJson()});
  }

  void _cropEnd() {
    room.commit();
    room.hold(null);
  }

  @override
  Widget build(BuildContext context) {
    final g = geo.copyWith(crop: shown), e = room.edits;
    final tex = _now.get(room.image!, g, widget.plain ? null : room.fx, e);
    final before = widget.split ? (e.copy()..ai = 'none') : null;
    final old = before == null ? null : _was.get(room.image!, g, room.fx, before);
    return LayoutBuilder(
      builder: (context, box) {
        final area = Size(
          math.max(1, box.maxWidth - (widget.cropping ? 80 : 0)), // 화면 끝의 뒤로 가기 제스처를 피한다
          math.max(1, box.maxHeight - (widget.cropping ? 24 : 0)),
        );
        final size = applyBoxFit(BoxFit.contain, Size(tex.width.toDouble(), tex.height.toDouble()), area).destination;
        final photo = CustomPaint(size: size, painter: _Photo(widget.renderer, tex, room.edits.copy(), widget.plain));
        return ClipRect(
          child: InteractiveViewer(
            transformationController: _view,
            maxScale: 8,
            panEnabled: !widget.cropping && widget.brush == null,
            scaleEnabled: !widget.cropping,
            child: SizedBox(
              width: box.maxWidth,
              height: box.maxHeight,
              child: Center(
                child: SizedBox.fromSize(
                  size: size,
                  child: Listener(
                    onPointerHover: (e) => _cursor(e.localPosition, size),
                    onPointerDown: (e) {
                      _cursor(e.localPosition, size);
                      if (widget.onSpot != null) _spotDown(e);
                      if (widget.brush != null) _touchDown(e, size);
                    },
                    onPointerMove: (e) {
                      _cursor(e.localPosition, size);
                      _spotMove(e);
                      if (widget.brush != null) _touchMove(e, size);
                    },
                    onPointerUp: (e) {
                      room.cursor(null);
                      _spotUp(e, size);
                      _touchUp(e, size); // 긋는 사이에 탭이 바뀌었어도 마무리한다
                    },
                    onPointerCancel: (e) {
                      room.cursor(null);
                      _taps.remove(e.pointer);
                      _spot = null;
                      _fingers.remove(e.pointer);
                      _touchCancel();
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        RepaintBoundary(child: photo),
                        if (old != null) ...[
                          ClipRect(
                            clipper: _Left(_cut),
                            child: CustomPaint(size: size, painter: _Photo(widget.renderer, old, before!, false)),
                          ),
                          _divider(size),
                        ],
                        if (widget.guide != null && !widget.plain)
                          if (room.fx?.face case final face?)
                            Positioned.fill(
                              child: IgnorePointer(child: CustomPaint(painter: _Guide(face, widget.guide!, geo, shown))),
                            ),
                        if (widget.cropping)
                          Positioned.fill(
                            child: GestureDetector(
                              key: const Key('crop'),
                              behavior: HitTestBehavior.opaque,
                              onPanStart: (d) => _cropStart(d.localPosition, size),
                              onPanUpdate: (d) => _cropMove(d.localPosition, size),
                              onPanEnd: (_) => _cropEnd(),
                              onPanCancel: _cropEnd,
                              child: CustomPaint(painter: _CropFrame(geo.crop)),
                            ),
                          ),
                        if (widget.brush != null)
                          Positioned.fill(
                            child: IgnorePointer(child: CustomPaint(painter: _Ring(_tip, _view, widget.showBrush ? size.center(Offset.zero) : null, _radius))),
                          ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ListenableBuilder(listenable: Listenable.merge([room.cursors, _view]), builder: (_, _) => _people(size)),
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ListenableBuilder(listenable: Listenable.merge([room.reactions, _view]), builder: (_, _) => _marks(size)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _divider(Size size) => Positioned(
    left: size.width * _cut - 28,
    top: 0,
    bottom: 0,
    width: 56,
    child: Semantics(
      label: '보정 전과 후를 나누는 선',
      slider: true,
      child: GestureDetector(
        key: const Key('split'),
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (d) => setState(() => _cut = (_cut + d.delta.dx / size.width).clamp(0.0, 1.0)),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(width: 2, color: ink),
            Align(
              alignment: const Alignment(0, .7),
              child: Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(color: ink, shape: BoxShape.circle),
                child: const Center(child: Ico(Ic.split, size: 22, color: night)),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// 이모지는 확대해도 크기가 그대로고, 가운데가 누른 자리에 온다
  Widget _marks(Size size) {
    final s = shown, k = 1 / _view.value.getMaxScaleOnAxis();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final r in room.reactions.value)
          if (s.inflate(.001).contains(r.at))
            Positioned(
              key: ObjectKey(r),
              left: (r.at.dx - s.left) / s.width * size.width - ReactMark.size / 2,
              top: (r.at.dy - s.top) / s.height * size.height - ReactMark.size / 2,
              child: Transform.scale(scale: k, child: ReactMark(r.emoji)),
            ),
      ],
    );
  }

  Widget _people(Size size) {
    final s = shown, k = 1 / _view.value.getMaxScaleOnAxis();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final p in room.people.values)
          if (p.cursor case final c? when s.inflate(.001).contains(c))
            AnimatedPositioned(
              key: ValueKey(p.id),
              duration: const Duration(milliseconds: 60),
              left: (c.dx - s.left) / s.width * size.width,
              top: (c.dy - s.top) / s.height * size.height,
              child: Transform.scale(
                scale: k,
                alignment: Alignment.topLeft,
                child: Pointer(name: p.name, color: p.color, url: p.pic == null ? null : room.server.resolve('/api/pic/${p.pic}')),
              ),
            ),
      ],
    );
  }
}

/// 회전·자르기·얼굴 보정까지 끝난 화면용 사진. 값이 바뀔 때만 다시 만든다.
class _Drawn {
  ui.Image? _tex, _src;
  Object? _fx;
  String _key = '';

  ui.Image get(ui.Image src, Geo g, Retouch? fx, Edits e) {
    final key = '${g.toJson()}|${fx == null ? '' : e.retouchKey}';
    if (_tex == null || key != _key || !identical(_src, src) || !identical(_fx, fx)) {
      _tex?.dispose();
      _tex = geoPreview(src, g, fx: fx, edits: e);
      _src = src;
      _fx = fx;
      _key = key;
    }
    return _tex!;
  }

  void dispose() => _tex?.dispose();
}

class _Left extends CustomClipper<Rect> {
  _Left(this.part);
  final double part;
  @override
  Rect getClip(Size s) => Rect.fromLTWH(0, 0, s.width * part, s.height);
  @override
  bool shouldReclip(_Left o) => o.part != part;
}

/// 얼굴 모양을 바꾸는 동안 보여 주는 원래 윤곽
class _Guide extends CustomPainter {
  _Guide(this.face, this.group, this.geo, this.shown);
  final Face face;
  final String group;
  final Geo geo;
  final Rect shown;
  @override
  void paint(Canvas c, Size s) {
    final line = Paint()
      ..color = const Color(0xb3ffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (final part in face.outline(group)) {
      final path = Path();
      for (final (i, p) in part.indexed) {
        final v = geo.place(p, face.src);
        final at = Offset((v.dx - shown.left) / shown.width * s.width, (v.dy - shown.top) / shown.height * s.height);
        i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
      }
      c.drawPath(dashPath(path, dashArray: CircularIntervalList([5, 5])), line);
    }
  }

  @override
  bool shouldRepaint(_Guide o) => true;
}

class _Photo extends CustomPainter {
  _Photo(this.r, this.tex, this.edits, this.plain);
  final Renderer r;
  final ui.Image tex;
  final Edits edits;
  final bool plain;
  @override
  void paint(Canvas canvas, Size size) => r.paint(canvas, Offset.zero & size, tex, edits, plain: plain);
  @override
  bool shouldRepaint(_Photo o) => true;
}

/// 붓이 닿는 크기
class _Ring extends CustomPainter {
  _Ring(this.tip, this.view, this.still, this.radius) : super(repaint: Listenable.merge([tip, view]));
  final ValueNotifier<Offset?> tip;
  final TransformationController view;
  final Offset? still;
  final double radius;
  @override
  void paint(Canvas c, Size s) {
    final at = tip.value ?? still;
    if (at == null) return;
    final k = 1 / view.value.getMaxScaleOnAxis();
    for (final (color, w) in [(const Color(0x66000000), 3.5), (const Color(0xffffffff), 1.6)]) {
      c.drawCircle(
        at,
        radius * k,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * k,
      );
    }
  }

  @override
  bool shouldRepaint(_Ring o) => o.still != still || o.radius != radius;
}

class _CropFrame extends CustomPainter {
  _CropFrame(this.crop);
  final Rect crop;
  @override
  void paint(Canvas c, Size s) {
    final r = Rect.fromLTRB(crop.left * s.width, crop.top * s.height, crop.right * s.width, crop.bottom * s.height);
    c.drawPath(Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & s), Path()..addRect(r)), Paint()..color = const Color(0xa6000000));
    final line = Paint()
      ..color = const Color(0x80ffffff)
      ..strokeWidth = 1;
    for (final k in [1 / 3, 2 / 3]) {
      c.drawLine(Offset(r.left + r.width * k, r.top), Offset(r.left + r.width * k, r.bottom), line);
      c.drawLine(Offset(r.left, r.top + r.height * k), Offset(r.right, r.top + r.height * k), line);
    }
    c.drawRect(
      r,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final thick = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.square;
    final n = math.min(20.0, math.min(r.width, r.height) / 3);
    for (final (p, dx, dy) in [(r.topLeft, n, n), (r.topRight, -n, n), (r.bottomLeft, n, -n), (r.bottomRight, -n, -n)]) {
      c.drawLine(p, p + Offset(dx, 0), thick);
      c.drawLine(p, p + Offset(0, dy), thick);
    }
  }

  @override
  bool shouldRepaint(_CropFrame o) => o.crop != crop;
}

/// 실제 사진으로 보여 주는 필터 목록
class FilterStrip extends StatefulWidget {
  const FilterStrip({super.key, required this.room, required this.renderer});
  final Room room;
  final Renderer renderer;
  @override
  State<FilterStrip> createState() => _FilterStripState();
}

class _FilterStripState extends State<FilterStrip> {
  ui.Image? _thumb, _src;

  @override
  void dispose() {
    _thumb?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    if (!identical(_src, room.image)) {
      _thumb?.dispose();
      _src = room.image;
      final f = Size(_src!.width.toDouble(), _src!.height.toDouble());
      final w = math.min(1.0, f.height / f.width), h = math.min(1.0, f.width / f.height);
      _thumb = geoPreview(_src!, Geo(crop: Rect.fromLTWH((1 - w) / 2, (1 - h) / 2, w, h)), maxEdge: 256);
    }
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 0),
      children: [
        for (final e in filters.entries)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Semantics(
              button: true,
              selected: room.edits.filter == e.key,
              child: GestureDetector(
                key: Key('filter-${e.key}'),
                onTap: () => room.set({'filter': e.key, 'filterAmt': 100}),
                child: Column(
                  children: [
                    Text(
                      e.value.$1,
                      style: TextStyle(
                        fontSize: 13,
                        color: room.edits.filter == e.key ? ink : dim,
                        fontWeight: room.edits.filter == e.key ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(width: 2, color: room.edits.filter == e.key ? ink : Colors.transparent),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CustomPaint(size: const Size(78, 78), painter: _Photo(widget.renderer, _thumb!, Edits()..filter = e.key, false)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
