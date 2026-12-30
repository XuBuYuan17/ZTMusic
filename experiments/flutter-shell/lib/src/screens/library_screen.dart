import 'package:flutter/material.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  static const _sections = [
    (Icons.favorite, '我喜欢的音乐', '0 首'),
    (Icons.library_music, '本地音乐', '未导入'),
    (Icons.history, '最近播放', '原型占位'),
    (Icons.cloud, '云盘', '未登录'),
    (Icons.queue_music, '播放队列', '原型占位'),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        children: [
          const Text('资料库',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('Flutter 原型 · 暂未接入数据源',
              style: TextStyle(fontSize: 13, color: Colors.white54)),
          const SizedBox(height: 16),
          for (final (icon, title, subtitle) in _sections)
            Card(
              color: Colors.white.withValues(alpha: 0.05),
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: Icon(icon, color: const Color(0xFF9C8FFF)),
                title: Text(title),
                subtitle: Text(subtitle,
                    style: const TextStyle(color: Colors.white54)),
                trailing: const Icon(Icons.chevron_right, color: Colors.white38),
              ),
            ),
        ],
      ),
    );
  }
}
