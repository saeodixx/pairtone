import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'edits.dart';
import 'retouch.dart';

class Renderer {
  Renderer(this.program);
  final ui.FragmentProgram program;
  static Renderer? _one;
  static Future<Renderer> load() async => _one ??= Renderer(await ui.FragmentProgram.fromAsset('shaders/adjust.frag'));

  /// [tex]에 보정을 입혀 [dst]에 그린다. [part]는 전체 결과(0..1) 중 이 조각의 위치.
  void paint(
    ui.Canvas canvas,
    ui.Rect dst,
    ui.Image tex,
    Edits e, {
    ui.Rect part = fullCrop,
    double? longEdge,
    bool plain = false,
    ui.FilterQuality quality = ui.FilterQuality.low,
  }) {
    double a(String k) => plain ? 0 : e.amount(k);
    final s = program.fragmentShader();
    final radius = math.max(1.0, (longEdge ?? math.max(tex.width, tex.height).toDouble()) / 1600);
    final u = [
      dst.width,
      dst.height,
      1 / tex.width,
      1 / tex.height,
      part.left,
      part.top,
      part.width,
      part.height,
      a('exposure'),
      a('contrast'),
      a('highlights'),
      a('shadows'),
      a('temp'),
      a('tint'),
      a('vibrance'),
      a('saturation'),
      math.max(0.0, a('sharpen')),
      a('fade').clamp(0.0, 1.0),
      a('vignette').clamp(-1.0, 1.0),
      radius,
    ];
    for (var i = 0; i < u.length; i++) {
      s.setFloat(i, u[i].toDouble());
    }
    s.setImageSampler(0, tex, filterQuality: quality);
    canvas.save();
    canvas.translate(dst.left, dst.top);
    canvas.drawRect(ui.Offset.zero & dst.size, ui.Paint()..shader = s);
    canvas.restore();
    s.dispose();
  }
}

/// 회전과 자르기를 적용해 결과의 [tile] 부분을 그린다. [out]은 전체 결과 크기.
/// [brush]가 있으면 원본 대신 그 붓(피부·얼굴 보정)으로 칠한다.
ui.Picture geoPicture(ui.Image src, Geo g, ui.Size out, ui.Rect tile, [ui.Paint? brush]) {
  final size = ui.Size(src.width.toDouble(), src.height.toDouble());
  final f = g.frame(size), r = g.cropPx(size), z = g.zoom(size);
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.translate(-tile.left, -tile.top);
  c.scale(out.width / r.width, out.height / r.height);
  c.translate(f.width / 2 - r.left, f.height / 2 - r.top);
  c.rotate(g.angle * math.pi / 180);
  c.scale(z * (g.fh ? -1 : 1), z * (g.fv ? -1 : 1));
  c.rotate(g.rot * math.pi / 2);
  if (brush != null) {
    c.translate(-size.width / 2, -size.height / 2);
    c.drawRect(ui.Offset.zero & size, brush);
    return rec.endRecording();
  }
  final exact = g.angle == 0 && out.width == r.width && out.height == r.height;
  c.drawImage(src, ui.Offset(-size.width / 2, -size.height / 2), ui.Paint()..filterQuality = exact ? ui.FilterQuality.none : ui.FilterQuality.medium);
  return rec.endRecording();
}

/// 화면용. 긴 변을 [maxEdge]로 제한한다. [fx]와 [edits]를 주면 피부·얼굴 보정까지 입힌다.
ui.Image geoPreview(ui.Image src, Geo g, {double maxEdge = 2048, Retouch? fx, Edits? edits}) {
  final full = g.output(ui.Size(src.width.toDouble(), src.height.toDouble()));
  final k = math.min(1.0, maxEdge / full.longestSide);
  final out = ui.Size(math.max(1, (full.width * k).round()).toDouble(), math.max(1, (full.height * k).round()).toDouble());
  final on = fx != null && edits != null && edits.retouches;
  // 많이 줄여 그릴 때는 미리 줄여 둔 원본을 써야 자글거리지 않는다
  final tex = on && full.longestSide > maxEdge * 1.4 ? fx.base : src;
  final p = geoPicture(tex, g, out, ui.Offset.zero & out, on ? fx.brush(tex, edits) : null);
  final image = p.toImageSync(out.width.toInt(), out.height.toInt());
  p.dispose();
  return image;
}

/// 홈 화면에 남길 작은 사진
Future<Uint8List> thumbnail(ui.Image src, Edits e, {Retouch? fx, double edge = 1100}) async {
  final r = await Renderer.load();
  final tex = geoPreview(src, e.geo, maxEdge: edge, fx: fx, edits: e);
  final rec = ui.PictureRecorder();
  r.paint(ui.Canvas(rec), ui.Rect.fromLTWH(0, 0, tex.width.toDouble(), tex.height.toDouble()), tex, e);
  final p = rec.endRecording(), done = await p.toImage(tex.width, tex.height);
  p.dispose();
  tex.dispose();
  final data = await done.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  final out = Rendered(Uint8List.sublistView(data!), done.width, done.height);
  done.dispose();
  return encode(out, png: false);
}

class Rendered {
  Rendered(this.rgba, this.width, this.height);
  final Uint8List rgba;
  final int width, height;
}

/// 원본 해상도로 전체를 그린다. GPU 한계를 넘지 않게 조각으로 나눈다.
Future<Rendered> renderFull(Renderer renderer, ui.Image src, Edits e, {Retouch? fx, int tile = 1024, void Function(double)? onProgress}) async {
  final out = e.geo.output(ui.Size(src.width.toDouble(), src.height.toDouble()));
  final w = out.width.toInt(), h = out.height.toInt();
  final pad = (math.max(w, h) / 1600).ceil() + 2; // 선명도가 옆 픽셀을 읽는 만큼
  final brush = fx != null && e.retouches ? fx.brush(src, e) : null;
  final bytes = Uint8List(w * h * 4);
  for (var y = 0; y < h; y += tile) {
    for (var x = 0; x < w; x += tile) {
      final tw = math.min(tile, w - x), th = math.min(tile, h - y);
      final x0 = math.max(0, x - pad), y0 = math.max(0, y - pad);
      final x1 = math.min(w, x + tw + pad), y1 = math.min(h, y + th + pad);
      final pw = x1 - x0, ph = y1 - y0;
      final area = ui.Rect.fromLTRB(x0.toDouble(), y0.toDouble(), x1.toDouble(), y1.toDouble());
      final gp = geoPicture(src, e.geo, out, area, brush);
      final tex = await gp.toImage(pw, ph);
      gp.dispose();
      final rec = ui.PictureRecorder();
      renderer.paint(
        ui.Canvas(rec),
        ui.Rect.fromLTWH(0, 0, pw.toDouble(), ph.toDouble()),
        tex,
        e,
        part: ui.Rect.fromLTWH(x0 / w, y0 / h, pw / w, ph / h),
        longEdge: out.longestSide,
      );
      final cp = rec.endRecording();
      final done = await cp.toImage(pw, ph);
      cp.dispose();
      final data = await done.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      tex.dispose();
      done.dispose();
      if (data == null) throw Exception('사진을 그리지 못했어요.');
      for (var row = 0; row < th; row++) {
        final from = ((y - y0 + row) * pw + (x - x0)) * 4;
        bytes.setRange(((y + row) * w + x) * 4, ((y + row) * w + x + tw) * 4, data.buffer.asUint8List(data.offsetInBytes), from);
      }
      onProgress?.call(((y * w) + (x + tw) * th) / (w * h));
    }
  }
  return Rendered(bytes, w, h);
}

/// JPG(화질 97) 또는 PNG(무손실). JPG에는 원본의 촬영 정보를 옮긴다.
Future<Uint8List> encode(Rendered r, {required bool png, Uint8List? original}) => compute(_encode, (r.rgba, r.width, r.height, png, original));

Uint8List _encode((Uint8List, int, int, bool, Uint8List?) a) {
  final (rgba, w, h, png, original) = a;
  if (!png) {
    // JPG는 투명을 담지 못하므로 흰 바탕에 얹는다
    for (var i = 0; i < rgba.length; i += 4) {
      final al = rgba[i + 3];
      if (al == 255) continue;
      for (var k = 0; k < 3; k++) {
        rgba[i + k] = (rgba[i + k] * al + 255 * (255 - al)) ~/ 255;
      }
      rgba[i + 3] = 255;
    }
  }
  final image = img.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, bytesOffset: rgba.offsetInBytes, numChannels: 4);
  if (png) return img.encodePng(image, level: 3);
  final jpg = img.encodeJpg(image, quality: 97, chroma: img.JpegChroma.yuv444);
  final exif = original == null ? null : exifSegment(original);
  if (exif == null) return jpg;
  return (BytesBuilder(copy: false)
        ..add(Uint8List.sublistView(jpg, 0, 2))
        ..add(exif)
        ..add(Uint8List.sublistView(jpg, 2)))
      .takeBytes();
}

/// 원본 JPG의 EXIF. 방향은 이미 반영했으니 1로 바꾸고, 보정 전 미리보기는 끊는다.
Uint8List? exifSegment(Uint8List b) {
  if (b.length < 4 || b[0] != 0xff || b[1] != 0xd8) return null;
  var i = 2;
  while (i + 10 < b.length && b[i] == 0xff && b[i + 1] != 0xda) {
    final end = i + 2 + (b[i + 2] << 8 | b[i + 3]);
    if (end > b.length) return null;
    if (b[i + 1] == 0xe1 && String.fromCharCodes(b, i + 4, i + 8) == 'Exif') {
      final seg = Uint8List.fromList(Uint8List.sublistView(b, i, end));
      try {
        final d = ByteData.sublistView(seg, 10);
        final en = d.getUint16(0) == 0x4949 ? Endian.little : Endian.big;
        final ifd = d.getUint32(4, en), n = d.getUint16(ifd, en);
        for (var k = 0; k < n; k++) {
          final at = ifd + 2 + k * 12;
          if (d.getUint16(at, en) == 0x0112) d.setUint16(at + 8, 1, en);
        }
        d.setUint32(ifd + 2 + n * 12, 0, en);
        return seg;
      } on RangeError {
        return null;
      }
    }
    i = end;
  }
  return null;
}
