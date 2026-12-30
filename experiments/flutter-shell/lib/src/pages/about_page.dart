import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../widgets/page_title.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = isMobile ? 16.0 : 8.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '关于', showBrand: isMobile, onBack: onBack),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(ZtRadii.lg),
            border: Border.all(color: c.divider),
          ),
          child: Column(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: LinearGradient(colors: [c.accent, c.accent.withValues(alpha: 0.7)]),
                ),
                child: const Icon(Icons.graphic_eq, color: Colors.white, size: 32),
              ),
              const SizedBox(height: 10),
              Text('哲听',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 4),
              Text('Flutter 迁移实验 · 0.1.0',
                  style: TextStyle(fontSize: 12, color: c.textSecondary)),
              const SizedBox(height: 10),
              Text(
                '第三方音乐播放器 · 仅供个人学习与技术交流',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final item in ['GitHub 仓库', '开源许可', '检查更新'])
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              tileColor: c.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZtRadii.md)),
              title: Text(item, style: TextStyle(fontSize: 14, color: c.text)),
              trailing: Icon(Icons.chevron_right, size: 18, color: c.textTertiary),
              onTap: () {},
            ),
          ),
      ],
    );
  }
}
