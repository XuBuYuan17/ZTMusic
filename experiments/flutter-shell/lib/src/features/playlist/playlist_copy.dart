/// 歌单页的边界文案与 hero 播放态，对照 DEV `pages/playlist-copy.ts` 与
/// `components/playlist-hero-content.ts`。
///
/// 搜索与排序只作用于**已加载**的曲目，而详情里的曲目在 DEV 是分批加载的：
/// - 一条都没有：`这个歌单还没有歌曲`
/// - 还有未加载的分页且过滤后为空：说明只在已加载范围内匹配
/// - 加载完：`没有匹配的歌曲`

/// 列表空态文案。
String playlistEmptyText({required int loadedCount, bool hasMore = false}) {
  if (loadedCount <= 0) return '这个歌单还没有歌曲';
  if (hasMore) return '已加载的 $loadedCount 首里没有匹配，继续下滑加载更多';
  return '没有匹配的歌曲';
}

/// 计数的完整语义（匹配 N 首 / 已加载 M 首），避免把局部结果说成全量。
String playlistCountLabel({
  required int visibleCount,
  required int loadedCount,
  bool hasMore = false,
}) {
  final base = '匹配 $visibleCount 首，已加载 $loadedCount 首';
  return hasMore ? '$base，还有未加载的歌曲' : base;
}

/// 歌单 hero 主按钮状态，对照 DEV `heroPlayback`（`playlist-hero-content.ts`）。
class PlaylistHeroPlayback {
  const PlaylistHeroPlayback({
    required this.toggle,
    required this.pressed,
    required this.label,
    required this.disabled,
  });

  /// true：当前播放曲目属于本歌单，主按钮是「暂停 / 继续当前曲目」；
  /// false：主按钮是「播放全部」。
  final bool toggle;

  /// 当前曲目属于本歌单且正在播放（按钮显示暂停图标）。
  final bool pressed;

  /// 按钮文案：暂停 / 播放（手持端）/ 播放全部（桌面）。
  final String label;

  /// 没有可见曲目且当前曲目也不属于本歌单时禁用。
  final bool disabled;
}

/// 对应 DEV `heroPlayback`：
/// - 当前曲目属于本歌单时走 toggle（即使暂停中，点了也是继续当前曲目而不是重开队列）；
/// - pressed = 属于本歌单且正在播放；
/// - 空闲文案手持端是「播放」，桌面是「播放全部」。
PlaylistHeroPlayback playlistHeroPlayback({
  required bool containsCurrentTrack,
  required bool playing,
  required int visibleCount,
  bool compact = false,
}) {
  final pressed = containsCurrentTrack && playing;
  final idleLabel = compact ? '播放' : '播放全部';
  return PlaylistHeroPlayback(
    toggle: containsCurrentTrack,
    pressed: pressed,
    label: pressed ? '暂停' : idleLabel,
    disabled: visibleCount == 0 && !containsCurrentTrack,
  );
}
