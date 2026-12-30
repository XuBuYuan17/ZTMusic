# features/startup — 启动动画 / 启动封面 / 壁纸层（占位，不接真实壁纸与音频）

- `launch_animation.dart`：`LaunchAnimation({super.key, VoidCallback? onFinished})`（`ConsumerStatefulWidget`）——1.6s 品牌动画：渐变方块 logo → 「哲听」→ 副标题依次渐显并轻微上移，最后整体淡出；点击任意位置补一段 200ms 淡出跳过，`AnimationStatus.completed` 后只回调一次。`ZtMotion.reduced(context)` 时不播放，首帧后直接回调并保持静止画面。背景是固定深色渐变，不依赖 `AuroraBackground`。接入：在 `app.dart` 里用 `Stack` 把它盖在 `AppShell` 上，`onFinished` 中翻本地 `bool` 移除自己。
- `startup_artwork.dart`：`StartupArtwork({super.key, required ZtTrack track})`（`StatelessWidget`）——`GlassPanel` 包裹 `CoverArt(56)` + 歌名 + 歌手 + 「正在恢复上次播放」+ 时长；`coverColors` 不足两色时走 `_coverColors` 兜底（`CoverArt` 内部是双色渐变断言）。接入：播放页空闲态或冷启动恢复占位，曲目传 `ref.watch(playerProvider).track`。
- `wallpaper_layer.dart`：`WallpaperLayer({super.key, Widget? child})`（`ConsumerStatefulWidget`）——背景媒体（演示态取当前曲目封面色的柔和渐变；接真实壁纸图替换私有 `_media` 即可）+ `ImageFiltered` 模糊 0–20 + 黑色遮罩 0.2–0.9，`child` 叠在最上层。`static WallpaperScope? maybeOf(BuildContext)` 向下暴露 `opacity / blur / onOpacityChanged / onBlurChanged`，会建立 InheritedWidget 依赖。
- 同文件 `WallpaperControls({super.key, required double opacity, required double blur, required ValueChanged<double> onOpacity, required ValueChanged<double> onBlur})`（`StatefulWidget`）——两条滑条（遮罩浓度、背景模糊）。内部镜像入参以跟随拖拽、`didUpdateWidget` 同步外部值，所以既能让设置页自己 `setState` 持有数值，也能在 `WallpaperLayer` 子树内用 `maybeOf` 直连实时壁纸层。
- 数值范围常量 `kWallpaperMinOpacity / kWallpaperMaxOpacity / kWallpaperMaxBlur`，滑条与 `WallpaperLayer` 共用，超范围入参会被钳制。
- 未落盘、未联网：壁纸与动效偏好都不写设置，仅本地/回调状态。未改 `app.dart` / `app_shell.dart` / `providers.dart` / `pubspec.yaml` 等任何其他文件，未新增依赖。
