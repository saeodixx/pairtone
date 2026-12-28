import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'account.dart';
import 'home.dart';
import 'main.dart';
import 'ui.dart';

/// 홈과 모아 보기에 쓰는 작은 사진. 가릴 때는 아주 작게 읽어 뭉갠다. 색만 남고 누구인지는 알 수 없다.
class RecentPhoto extends StatelessWidget {
  const RecentPhoto(this.account, this.r, {super.key, this.fit = BoxFit.cover});
  final Account account;
  final Recent r;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) {
    final f = account.thumb(r), show = account.showPhotos;
    if (f == null) return const ColoredBox(color: panel);
    final photo = Image.file(
      f,
      key: ValueKey(show),
      fit: show ? fit : BoxFit.cover,
      cacheWidth: show ? null : 6,
      errorBuilder: (_, _, _) => const ColoredBox(color: panel),
    );
    return show
        ? photo
        : ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24, tileMode: TileMode.clamp),
            child: photo,
          );
  }
}

/// 남은 날. 내일까지면 흰색으로 눈에 띄게
class LeftDays extends StatelessWidget {
  const LeftDays(this.r, this.size, {super.key});
  final Recent r;
  final double size;
  @override
  Widget build(BuildContext context) => Text(
    vanishes(r.until),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: size, color: daysLeft(r.until) <= 1 ? ink : dim),
  );
}

Uri? recentPic(Account account, Recent r, String? pic) => pic == null ? null : account.picUrl(pic, Uri.parse(r.server));

String _names(Recent r) => r.people.isEmpty ? '혼자' : r.people.map((p) => p.name).take(2).join(', ');

/// 네모난 사진과 남은 날. 누르면 그 사진 화면으로 간다.
class RecentTile extends StatelessWidget {
  const RecentTile(this.account, this.r, {super.key, this.names = false, this.radius = 18});
  final Account account;
  final Recent r;
  final bool names;
  final double radius;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PhotoPage(account, r))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RecentPhoto(account, r),
                    if (r.people.isNotEmpty)
                      Positioned(
                        left: 7,
                        bottom: 7,
                        child: Avatar(url: recentPic(account, r, r.people.first.pic), size: 28, ring: ground, label: r.people.first.name),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 7),
            if (names)
              Text(
                _names(r),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            LeftDays(r, 13),
          ],
        ),
      ),
    ),
  );
}

/// 한 줄에 [across]장씩 놓는다
class RecentGrid extends StatelessWidget {
  const RecentGrid(this.account, this.list, {super.key, this.across = 2, this.names = false});
  final Account account;
  final List<Recent> list;
  final int across;
  final bool names;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 10.0;
      final w = (box.maxWidth - gap * (across - 1)) / across;
      return Wrap(
        spacing: gap,
        runSpacing: 18,
        children: [
          for (final r in list)
            SizedBox(
              width: w.floorToDouble(),
              child: RecentTile(account, r, names: names, radius: across == 2 ? 24 : 18),
            ),
        ],
      );
    },
  );
}

/// 같이 보정한 사진 모아 보기
class Album extends StatefulWidget {
  const Album(this.account, {super.key});
  final Account account;
  @override
  State<Album> createState() => _AlbumState();
}

class _AlbumState extends State<Album> {
  static const _all = '모두', _soon = '곧 사라짐';
  (bool friend, String name) _on = (false, _all);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.account,
    builder: (context, _) {
      final all = widget.account.recents;
      final names = {
        for (final r in all)
          for (final p in r.people) p.name,
      };
      final chips = [(false, _all), if (all.any((r) => daysLeft(r.until) <= 1)) (false, _soon), for (final n in names) (true, n)];
      final on = chips.contains(_on) ? _on : chips.first;
      final list = [
        for (final r in all)
          if (on == (false, _all) || (on == (false, _soon) ? daysLeft(r.until) <= 1 : r.people.any((p) => p.name == on.$2))) r,
      ];
      return SubPage(
        '보정한 사진',
        child: all.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    '아직 보정한 사진이 없어요.\n홈에서 새 사진을 골라 친구를 불러 보세요.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, height: 1.6, color: dim),
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        for (final c in chips)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Semantics(
                              selected: c == on,
                              child: Pill(c.$2, () => setState(() => _on = c), strong: c == on, height: 48),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: RecentGrid(widget.account, list, names: true)),
                ],
              ),
      );
    },
  );
}

/// 같이 보정한 사진 한 장
class PhotoPage extends StatelessWidget {
  const PhotoPage(this.account, this.first, {super.key});
  final Account account;
  final Recent first;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account,
    builder: (context, _) {
      // 다시 보정하고 돌아오면 기록이 새것으로 바뀌어 있다
      final r = account.recents.where((r) => r.code == first.code && r.server == first.server).firstOrNull;
      if (r == null) {
        return const SubPage(
          '사라진 사진',
          child: Center(
            child: Text('기간이 지나 방에서 지워졌어요.', style: TextStyle(fontSize: 15, color: dim)),
          ),
        );
      }
      final alone = r.people.isEmpty;
      void open({bool save = false}) => openRoom(context, account, Uri.parse(r.server), r.code, save: save);
      return SubPage(
        alone ? '혼자 보정한 사진' : '${withJosa(_names(r), '과', '와')} 보정한 사진',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: panel),
                      RecentPhoto(account, r, fit: BoxFit.contain),
                      Positioned(
                        top: 10,
                        right: 10,
                        child: IcoButton(
                          account.showPhotos ? Ic.eye : Ic.eyeOff,
                          account.showPhotos ? '사진 가리기' : '사진 보이기',
                          account.togglePhotos,
                          bg: const Color(0xf01c1c1e),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (!alone) ...[Avatar(url: recentPic(account, r, r.people.first.pic), size: 46, label: r.people.first.name), const SizedBox(width: 12)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${r.at.month}월 ${r.at.day}일에 ${alone ? '혼자' : '같이'} 보정', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        LeftDays(r, 14),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text('남기고 싶으면 사라지기 전에 사진첩에 저장해요.', style: TextStyle(fontSize: 14, height: 1.4, color: dim)),
              const SizedBox(height: 16),
              Pill('사진첩에 저장', () => open(save: true), icon: Ic.save, height: 56, wide: true),
              const SizedBox(height: 10),
              Pill('이어서 보정하기', open, strong: false, height: 56, wide: true),
            ],
          ),
        ),
      );
    },
  );
}

/// 친구 한 명
class FriendPage extends StatefulWidget {
  const FriendPage(this.account, this.first, {super.key});
  final Account account;
  final Friend first;
  @override
  State<FriendPage> createState() => _FriendPageState();
}

class _FriendPageState extends State<FriendPage> {
  Account get account => widget.account;
  bool _busy = false;

  Future<void> _call(Friend f) async {
    setState(() => _busy = true);
    await newRoom(context, account, friend: f);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cut(Friend f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${withJosa(f.name, '과', '와')} 친구를 끊을까요?'),
        content: const Text('서로의 친구 목록에서 사라져요. 다시 하려면 아이디로 새로 등록해야 해요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('친구 끊기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    account.remove(f.id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account,
    builder: (context, _) {
      final f = account.friends.where((f) => f.id == widget.first.id).firstOrNull ?? widget.first;
      final photos = [
        for (final r in account.recents)
          if (r.withFriend(f)) r,
      ];
      return SubPage(
        '',
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            Center(
              child: Avatar(url: f.pic == null ? null : account.picUrl(f.pic!), size: 96, live: f.online, label: f.name),
            ),
            const SizedBox(height: 14),
            Text(
              f.name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5),
            ),
            const SizedBox(height: 4),
            Text(
              '${f.id}${f.online ? ', 접속 중' : (f.seen == null ? '' : ', ${ago(f.seen!)} 접속')}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: dim),
            ),
            const SizedBox(height: 20),
            Pill(_busy ? '부르는 중' : '사진 같이 보정하자고 부르기', _busy ? null : () => _call(f), icon: Ic.invite, height: 56, wide: true),
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 28, 0, 12),
              child: Text('${withJosa(f.name, '과', '와')} 보정한 사진', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            if (photos.isEmpty) const Text('아직 같이 보정한 사진이 없어요.', style: TextStyle(fontSize: 15, color: dim)) else RecentGrid(account, photos, across: 3),
            const SizedBox(height: 28),
            Center(
              child: TextButton(
                onPressed: () => _cut(f),
                child: const Text('친구 끊기', style: TextStyle(fontSize: 15, color: dim)),
              ),
            ),
          ],
        ),
      );
    },
  );
}
