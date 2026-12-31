import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/account_providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import '../../widgets/section_header.dart';

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  static const _stats = [
    ('累计听歌', '1.5万'),
    ('喜欢歌曲', '220'),
    ('我的歌单', '10'),
  ];

  static const _tags = ['音乐收藏家', '深夜伴听'];
  static const _boundTag = '网易云已绑定';

  static const _entries = [
    _Entry('我喜欢的音乐', Icons.favorite_outline),
    _Entry('最近播放', Icons.history),
    _Entry('本地音乐', Icons.library_music_outlined),
    _Entry('云盘', Icons.cloud_outlined),
    _Entry('听歌统计', Icons.bar_chart_rounded),
    _Entry('消息', Icons.chat_bubble_outline),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final pad = isMobile ? 16.0 : 8.0;
    final AccountState account = ref.watch(accountProvider);

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '个人主页', showBrand: isMobile, onBack: onBack),
        const SizedBox(height: 16),
        _headerCard(c, account),
        const SizedBox(height: 12),
        _statsCard(c),
        const SizedBox(height: 22),
        const SectionHeader(title: '快捷入口'),
        const SizedBox(height: 10),
        _entriesGrid(c),
      ],
    );
  }

  Widget _headerCard(ZtColors c, AccountState account) {
    final bool loggedIn = account.loggedIn;
    final String trimmedNickname = account.nickname.trim();
    final String nickname = loggedIn
        ? (trimmedNickname.isEmpty ? '网易云用户' : trimmedNickname)
        : '哲听用户';
    final String initial = nickname.isEmpty ? '哲' : nickname.substring(0, 1);
    final String? avatarUrl = loggedIn ? account.avatarUrl : null;
    final String? uid = loggedIn ? account.uid : null;
    final List<String> tags = <String>[
      ..._tags,
      if (loggedIn) _boundTag,
    ];

    final Widget fallbackAvatar = Container(
      width: 68,
      height: 68,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.accent, c.accent.withValues(alpha: 0.6)],
        ),
      ),
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );

    final Widget avatar = avatarUrl != null && avatarUrl.trim().isNotEmpty
        ? ClipOval(
            child: Image.network(
              avatarUrl.trim(),
              width: 68,
              height: 68,
              fit: BoxFit.cover,
              errorBuilder: (
                BuildContext context,
                Object error,
                StackTrace? stackTrace,
              ) =>
                  fallbackAvatar,
            ),
          )
        : fallbackAvatar;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        border: Border.all(color: c.divider),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(c.surface, c.accent, 0.16)!, c.surface],
        ),
      ),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: c.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.accentSoft,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        'Lv.9',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: c.accent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  loggedIn
                      ? '把喜欢的声音都收藏在这里'
                      : '未登录 · 登录后同步网易云账号',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
                if (uid != null && uid.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'UID ${uid.trim()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: c.textTertiary),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in tags)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: c.active,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          tag,
                          style: TextStyle(fontSize: 11, color: c.textSecondary),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statsCard(ZtColors c) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _stats.length; i++) ...[
            if (i > 0) Container(width: 1, height: 28, color: c.divider),
            Expanded(
              child: Column(
                children: [
                  Text(
                    _stats[i].$2,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _stats[i].$1,
                    style: TextStyle(fontSize: 11, color: c.textTertiary),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _entriesGrid(ZtColors c) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cols = width > 760 ? 6 : (width > 520 ? 4 : 3);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _entries.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.98,
          ),
          itemBuilder: (context, i) {
            final entry = _entries[i];
            return ZtPressable(
              onTap: () {
                final messenger = ScaffoldMessenger.maybeOf(context);
                messenger?.hideCurrentSnackBar();
                messenger?.showSnackBar(
                  SnackBar(
                    content: Text('打开「${entry.label}」（演示）'),
                    duration: const Duration(milliseconds: 1600),
                  ),
                );
              },
              borderRadius: BorderRadius.circular(ZtRadii.lg),
              semanticLabel: entry.label,
              hoverColor: c.hover,
              child: Container(
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(ZtRadii.lg),
                  border: Border.all(color: c.divider),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.accentSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(entry.icon, size: 20, color: c.accent),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        entry.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: c.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _Entry {
  const _Entry(this.label, this.icon);

  final String label;
  final IconData icon;
}
