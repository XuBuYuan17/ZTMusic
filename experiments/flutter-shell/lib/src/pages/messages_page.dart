import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/pressable.dart';

class MessagesPage extends ConsumerWidget {
  const MessagesPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  static const _filters = ['全部 58', '私信 28', '通知 30', '提及 0'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final pad = isMobile ? 16.0 : 8.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '通知', subtitle: '查看新歌提醒、系统通知与音乐分享',
            showBrand: isMobile, onBack: onBack),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _filters.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: i == 0 ? c.accentSoft : c.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: i == 0 ? Colors.transparent : c.divider),
                ),
                child: Text(
                  _filters[i],
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                    color: i == 0 ? c.accent : c.textSecondary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        for (final n in ztNotifications)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ZtPressable(
              borderRadius: BorderRadius.circular(ZtRadii.md),
              hoverColor: c.hover,
              semanticLabel: '${n.kind}：${n.title}',
              pressedScale: 0.985,
              onTap: n.kind == '私信'
                  ? () => ref.read(openedChatProvider.notifier).state = n.title
                  : null,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  border: Border.all(color: c.divider),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.accentSoft,
                      ),
                      child: Icon(
                        n.kind == '私信' ? Icons.mail_outline : Icons.notifications_none,
                        size: 18,
                        color: c.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(n.title,
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                              const SizedBox(width: 6),
                              Text(n.kind, style: TextStyle(fontSize: 11, color: c.textTertiary)),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(n.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: c.textSecondary)),
                        ],
                      ),
                    ),
                    if (n.kind == '私信')
                      Icon(Icons.chevron_right, size: 18, color: c.textTertiary),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
