# social 社交预览与预览卡片（Flutter 实验壳）

对照 Tauri 版 `SocialPreview.svelte` / `SocialPreviewSection.svelte` / `PreviewCard.svelte`，UI 先行、演示数据自备。

- `PreviewCard({Key? key, required String title, required String subtitle, List<Color> colors = 紫蓝渐变, String label = '', double size = 140, VoidCallback? onTap, String? badge})` — StatelessWidget；宽 = size 的小预览卡：渐变封面（label 空则取 title 首字）+ 标题/副标题 + 可选左上角标。
- `SocialPreview({Key? key, required String title, required String subtitle, List<ZtTrack> tracks = const [], VoidCallback? onTap, VoidCallback? onPlay})` — StatelessWidget；单行社交动态：头像渐变圆 + 「xxx 正在听」+ 最多 3 张曲目小封面 + 播放钮（onPlay 非空才显示；不直接依赖 provider）。
- `SocialPreviewSection({Key? key, String title = '好友在听'})` — ConsumerWidget；横滑一排 SocialPreview（5 条演示数据引用 ztTracks），播放走 playerProvider.notifier.playTrack，其余点击 SnackBar 占位。

接入建议：发现页（explore）插在推荐模块之后；资料库/个人主页可仿原 Svelte 双列布局（我的关注 / 我的粉丝，宽屏并排、窄屏堆叠）直接复用 SocialPreview。
