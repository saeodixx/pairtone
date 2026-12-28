import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'account.dart';
import 'main.dart';
import 'ui.dart';

/// 사진첩에 저장한 바로 뒤의 화면
class Saved extends StatelessWidget {
  const Saved({super.key, required this.bytes, required this.name, required this.size});

  /// 저장한 파일 그대로
  final Uint8List bytes;
  final String name;
  final Size size;

  /// 파일 앞머리로 알아낸 형식
  static String format(Uint8List b) => switch (b.firstOrNull) {
    0xff => 'JPG',
    0x89 => 'PNG',
    0x52 => 'WEBP',
    _ => 'HEIC',
  };

  Future<void> _share(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox, f = format(bytes), ext = f.toLowerCase();
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'image/${f == 'JPG' ? 'jpeg' : ext}')],
          fileNameOverrides: ['$name.$ext'],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (context.mounted) say(context, '다른 앱을 열지 못했어요. 사진은 사진첩에 저장돼 있어요.');
    }
  }

  @override
  Widget build(BuildContext context) => SubPage(
    '',
    close: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Image(
                  image: ResizeImage(MemoryImage(bytes), width: 1400, height: 1400, policy: ResizeImagePolicy.fit),
                  fit: BoxFit.contain,
                  semanticLabel: '저장한 사진',
                  errorBuilder: (_, _, _) => const SizedBox.square(
                    dimension: 160,
                    child: ColoredBox(
                      color: panel,
                      child: Center(child: Ico(Ic.photo, size: 40, color: dim)),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            '사진첩에 저장했어요',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5),
          ),
          const SizedBox(height: 8),
          Text(
            '${size.width.toInt()} × ${size.height.toInt()}, ${format(bytes)}\n방에 둔 사진은 아무도 안 열면 ${Recent.keep.inDays}일 뒤 사라져요.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, height: 1.5, color: dim),
          ),
          const SizedBox(height: 20),
          Builder(builder: (b) => Pill('다른 앱으로 보내기', () => _share(b), icon: Ic.send, height: 56, wide: true)),
          const SizedBox(height: 10),
          Pill('이어서 보정하기', () => Navigator.pop(context), strong: false, height: 56, wide: true),
        ],
      ),
    ),
  );
}
