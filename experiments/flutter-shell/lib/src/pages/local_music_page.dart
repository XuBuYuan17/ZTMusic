import 'package:flutter/material.dart';

import '../features/local_music/local_music_content.dart';

class LocalMusicPage extends StatelessWidget {
  const LocalMusicPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return LocalMusicContent(isMobile: isMobile, onBack: onBack);
  }
}
