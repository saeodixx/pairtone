import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'account.dart';
import 'edits.dart';
import 'main.dart';
import 'room.dart';
import 'ui.dart';

const _glass = Color(0xf52a2a2d);

/// 사진 오른쪽 끝에 숨어 있는 이모지 서랍. 밀거나 눌러서 꺼낸다.
class ReactDock extends StatelessWidget {
  const ReactDock({
    super.key,
    required this.open,
    required this.picked,
    required this.to,
    required this.hint,
    required this.onOpen,
    required this.onPick,
    required this.onSettings,
  });
  final bool open, hint;
  final String? picked;
  final String to; // 받을 친구 이름
  final void Function(bool) onOpen;
  final void Function(String?) onPick;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onHorizontalDragUpdate: (d) {
      if (d.delta.dx < -1 && !open) onOpen(true);
      if (d.delta.dx > 1 && open) onOpen(false);
    },
    child: open ? _drawer() : KeepEdge(child: _handle()),
  );

  Widget _handle() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Semantics(
        button: true,
        label: '이모지 꺼내기',
        excludeSemantics: true,
        child: GestureDetector(
          key: const Key('react-handle'),
          behavior: HitTestBehavior.opaque,
          onTap: () => onOpen(true),
          child: SizedBox(
            width: 48,
            height: 72,
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: 36,
                height: 72,
                decoration: const BoxDecoration(
                  color: _glass,
                  borderRadius: BorderRadius.horizontal(left: Radius.circular(20)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 3,
                      height: 22,
                      decoration: BoxDecoration(color: const Color(0xff8a8a90), borderRadius: BorderRadius.circular(2)),
                    ),
                    const SizedBox(width: 4),
                    Text(reacts.first, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 18)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      if (hint)
        Container(
          margin: const EdgeInsets.only(top: 8, right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(18)),
          child: const Text(
            '밀면 이모지가 나와요',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: night),
          ),
        ),
    ],
  );

  Widget _drawer() => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      label: '$to에게 이모지 보내기',
      child: Container(
        width: 60,
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(30)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 작은 화면에서는 이모지만 밀어서 본다. 넣어 두기는 늘 보인다
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final e in reacts)
                      Semantics(
                        button: true,
                        selected: picked == e,
                        label: '$e 고르기',
                        excludeSemantics: true,
                        child: GestureDetector(
                          key: Key('react-$e'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onPick(picked == e ? null : e),
                          child: Container(
                            width: 60,
                            height: 52,
                            alignment: Alignment.center,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              width: 46,
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: picked == e ? const Color(0xff4a4a4f) : Colors.transparent,
                                border: Border.all(width: 2, color: picked == e ? ink : Colors.transparent),
                              ),
                              child: Text(
                                e,
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(fontSize: picked == e ? 28 : 25, height: 1.15),
                              ),
                            ),
                          ),
                        ),
                      ),
                    IcoButton(Ic.tune, '이모지 반응 설정', onSettings),
                  ],
                ),
              ),
            ),
            IcoButton(Ic.right, '이모지 넣어 두기', () => onOpen(false)),
          ],
        ),
      ),
    ),
  );
}

/// 화면 끝에 붙은 [child] 자리에서는 안드로이드의 '뒤로 가기' 밀기가 먹지 않게 한다.
/// 이게 없으면 손잡이를 밀다가 방에서 나가 버린다.
class KeepEdge extends SingleChildRenderObjectWidget {
  const KeepEdge({super.key, required Widget super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _KeepEdge(MediaQuery.devicePixelRatioOf(context));
  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) =>
      (renderObject as _KeepEdge).ratio = MediaQuery.devicePixelRatioOf(context);
}

class _KeepEdge extends RenderProxyBox {
  _KeepEdge(this.ratio);
  static const _channel = OptionalMethodChannel('pairtone/edge');
  double ratio;
  List<int>? _sent;

  // 자리가 바뀌면 반드시 다시 그려지므로 그릴 때 잰다
  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final r = localToGlobal(Offset.zero) & size;
    final at = [r.left, r.top - 16, r.right, r.bottom + 16].map((v) => (v * ratio).round()).toList();
    if (_sent != null && listEquals(at, _sent)) return;
    _sent = at;
    _channel.invokeMethod<void>('keep', at);
  }

  @override
  void detach() {
    _sent = null;
    _channel.invokeMethod<void>('keep');
    super.detach();
  }
}

/// 누른 자리에 톡 튀어나왔다가 사라지는 이모지. 크기는 [size] 그대로 가운데에 놓는다.
class ReactMark extends StatelessWidget {
  const ReactMark(this.emoji, {super.key});
  final String emoji;
  static const size = 56.0;
  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 2500),
      builder: (_, v, child) => Opacity(
        opacity: v > .86 ? ((1 - v) / .14).clamp(0.0, 1.0) : 1,
        child: Transform.scale(scale: still || v > .1 ? 1 : .5 + Curves.easeOutBack.transform(v / .1) * .5, child: child),
      ),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(width: 2, color: const Color(0x8cf7f7f7)),
        ),
        child: Text(emoji, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 34, height: 1.15)),
      ),
    );
  }
}

/// 이모지 받기를 켜고 끄는 창
Future<void> showReactSettings(BuildContext context, Account account, Room room) => showPanel<void>(
  context,
  '이모지 반응',
  (c) => [
    StatefulBuilder(
      builder: (_, set) {
        final on = account.hearReacts && room.hear;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _toggle('이모지 받기', on ? '끄면 친구가 보내도 안 보여요' : '지금은 친구가 보내도 안 보여요', on, (v) {
              account.setReacts(hear: v);
              set(() => room.hear = v);
            }),
            _toggle('진동', '받을 때 살짝 울려요', account.buzzReacts, on ? (v) => set(() => account.setReacts(buzz: v)) : null),
            const SizedBox(height: 14),
            Pill(
              '이 방에서만 끄기',
              on
                  ? () {
                      room.hear = false;
                      Navigator.pop(c);
                    }
                  : null,
              strong: false,
              height: 54,
              wide: true,
            ),
          ],
        );
      },
    ),
  ],
);

Widget _toggle(String name, String about, bool on, void Function(bool)? set) => MergeSemantics(
  child: InkWell(
    borderRadius: BorderRadius.circular(18),
    onTap: set == null ? null : () => set(!on),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(about, style: const TextStyle(fontSize: 14, color: dim)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            value: on,
            onChanged: set,
            activeThumbColor: night,
            activeTrackColor: ink,
            inactiveThumbColor: dim,
            inactiveTrackColor: raised,
            trackOutlineColor: WidgetStatePropertyAll(on ? ink : const Color(0xff77777c)),
          ),
        ],
      ),
    ),
  ),
);
