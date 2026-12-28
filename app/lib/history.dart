import 'package:flutter/material.dart' hide Step;

import 'account.dart';
import 'edits.dart';
import 'main.dart';
import 'room.dart';
import 'touch.dart';
import 'ui.dart';

/// 보정 항목의 이름
String adjustName(String key) => switch (key) {
  'geo' => '자르기',
  'filter' || 'filterAmt' => '필터',
  'ai' || 'aiAmt' => 'AI 보정',
  _ => key == 'touch' || isTouch(key) ? '터치 보정' : everything.where((a) => a.key == key).firstOrNull?.name ?? '사진',
};

/// 기록 한 줄의 이름과 그때의 값
(String, String) stepText(Step s) {
  if (s.label != null) return (s.label!, '');
  if (s.kinds.length != 1) return ('보정 ${s.kinds.length}가지', '');
  final k = s.kinds.first, e = s.after;
  return (
    adjustName(k),
    switch (k) {
      'filter' => filters[e.filter]!.$1,
      'ai' => ais[e.ai]?.$1 ?? '끔',
      'geo' => '',
      'touch' => e.touches.isEmpty ? '지움' : '',
      _ => () {
        final v = e.values[k] ?? 0;
        return v > 0 && everything.firstWhere((a) => a.key == k).min < 0 ? '+$v' : '$v';
      }(),
    },
  );
}

/// 누가 무엇을 바꿨는지 보고, 그때로 되돌린다.
Future<void> showHistory(BuildContext context, Room room) => showPanel<void>(context, '보정 기록', (_) => [_History(room)]);

class _History extends StatefulWidget {
  const _History(this.room);
  final Room room;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  Step? _on;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.room,
    builder: (context, _) {
      final room = widget.room, log = room.log;
      final at = _on == null ? -1 : log.indexOf(_on!), after = at < 0 ? 0 : log.length - 1 - at;
      final can = after > 0 && room.canRewind(_on!);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .42),
            child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [for (final s in log.reversed) _row(room, s, s == log.last)]),
          ),
          const SizedBox(height: 12),
          Text(
            at < 0 || after == 0
                ? '돌아갈 때를 골라요.'
                : !can
                ? '지금 모습과 같아요.'
                : '이때로 돌아가면 뒤에 한 보정 $after개가 사라져요.${room.together ? ' 친구 화면도 함께 바뀌고, 같이 있을 때는 얼굴 보정만 돌아가요.' : ''}',
            style: const TextStyle(fontSize: 14, height: 1.45, color: dim),
          ),
          const SizedBox(height: 14),
          Pill(
            '이때로 되돌리기',
            can
                ? () {
                    room.rewind(_on!);
                    Navigator.pop(context);
                  }
                : null,
            icon: Ic.undo,
            height: 56,
            wide: true,
          ),
        ],
      );
    },
  );

  Widget _row(Room room, Step s, bool now) {
    final (name, value) = stepText(s);
    final who = s.mine ? room.me : s.who;
    final by = s.mine ? '나, ' : (who == null ? '' : '${who.name}, ');
    return Semantics(
      selected: s == _on,
      button: !now,
      child: Material(
        color: s == _on ? raised : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: now ? null : () => setState(() => _on = s),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                if (who == null)
                  const SizedBox.square(
                    dimension: 40,
                    child: Center(child: Ico(Ic.photo, size: 22, color: dim)),
                  )
                else
                  ExcludeSemantics(
                    child: Avatar(url: who.pic == null ? null : room.server.resolve('/api/pic/${who.pic}'), size: 40, ring: who.color, label: who.name),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 1),
                      Text('$by${ago(s.at)}${now ? ', 지금' : ''}', style: const TextStyle(fontSize: 14, color: dim)),
                    ],
                  ),
                ),
                if (value.isNotEmpty) Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
