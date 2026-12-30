import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/track_tile.dart';

class RecentPage extends StatelessWidget {
  const RecentPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = isMobile ? 16.0 : 8.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(
          title: '最近播放',
          showBrand: isMobile,
          onBack: onBack,
          trailing: Text('${ztRecentTracks.length} 首', style: TextStyle(fontSize: 12, color: c.textSecondary)),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < ztRecentTracks.length; i++)
          TrackTile(track: ztRecentTracks[i], index: i),
      ],
    );
  }
}
