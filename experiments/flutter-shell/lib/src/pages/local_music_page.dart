import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../widgets/page_title.dart';

class LocalMusicPage extends StatelessWidget {
  const LocalMusicPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = isMobile ? 16.0 : 8.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '本地音乐', showBrand: isMobile, onBack: onBack),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(ZtRadii.lg),
            border: Border.all(color: c.divider),
          ),
          child: Column(
            children: [
              Icon(Icons.folder_open_outlined, size: 40, color: c.textTertiary),
              const SizedBox(height: 10),
              Text('还没有本地音乐',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
              const SizedBox(height: 6),
              Text('导入本地音频文件，或连接 WebDAV 音乐库',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: c.textSecondary)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton(onPressed: () {}, child: const Text('选择音频文件')),
                  OutlinedButton(onPressed: () {}, child: const Text('连接 WebDAV')),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
