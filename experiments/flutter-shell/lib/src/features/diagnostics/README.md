# features/diagnostics — 诊断/调试与预览 UI（演示数据，不接真实采集）

- `frame_diagnostics_page.dart`：`class FrameDiagnosticsPage extends ConsumerStatefulWidget`，`const FrameDiagnosticsPage({super.key, this.isMobile = false, this.onBack})`（`isMobile` 控制品牌行与外边距，`onBack` 非空时标题显示返回）。返回裸 `ListView`，标题「界面性能」；含 6 个指标卡（回调频率/平均帧耗时/掉帧数/最长帧/GPU/内存）、`Timer.periodic` 每 1 秒的确定性演示波动（「开始采样 / 停止采样」切换，`dispose` 取消）、最近 12 条采样日志与清除入口。
- `playback_diagnostics_page.dart`：`class PlaybackDiagnosticsPage extends ConsumerStatefulWidget`，同上签名，返回裸 `ListView`，标题「播放诊断」；读 `playerProvider` 显示当前曲目/播放态/队列位置，演示字段为解析耗时、URL 来源（standard/higher/ex/fallback 可选）、缓冲时长、音质、输出设备、错误记录空态与最近点播记录；按钮只写本地刷新时间戳。
- `cover_preview.dart`：`Future<void> showCoverPreview(BuildContext context, {required ZtTrack track})` 弹出圆角 Dialog（主题 `surface`、遮罩 `black54` 同色系、点遮罩或关闭按钮退出）；`class CoverPreviewCard extends StatelessWidget`，`const CoverPreviewCard({super.key, required this.track})` 可单独嵌入，宽度由父级决定（父级宽度无界时按 240 兜底），点击同样调用 `showCoverPreview`。
- 建议接入点：`advanced_settings_page.dart` 的「播放诊断 / 界面性能采样」两行改为 `Navigator.push` 或设置内嵌页面切换到这两个 Page；`track_tile.dart` / 播放页封面的点击手势调用 `showCoverPreview(context, track: track)`，歌曲信息类页面可嵌 `CoverPreviewCard`。
- 约束：未改任何已有文件，未新增 pub 依赖，图标只用仓库已出现的 `Icons.*`；动效与配色走 `ZtMotion` / `ZtColors` / `ZtRadii`，卡片复用 `settings_kit.dart`。
