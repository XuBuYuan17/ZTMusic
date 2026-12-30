# settings 子页（Flutter 实验壳）

- `AppearanceSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — ConsumerWidget；主题模式写入 `themeModeProvider`，布局/歌词字号/动态效果为本地演示状态。
- `PlaybackSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — ConsumerStatefulWidget；播放开关与音质偏好（自绘单选）均为本地状态。
- `AudioSourceSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatefulWidget；音源开关本地状态，LX 自定义音源用箭头占位。
- `SyncSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatefulWidget；「立即同步」本地转圈 2 秒后变「已完成」占位。
- 共用组件在 `settings_kit.dart`：`SettingsCard`、`SettingsSectionTitle`、`SettingsSwitchRow`、`SettingsRadioDot`、`SettingsPrimaryButton`。

接入方式：在 `settings_page.dart` 中加 L4 子导航（本地 enum/int 状态切换子页），或从设置卡片 `ZtPressable` 进入；统一传 `isMobile` 与 `onBack`（返回时清空子页状态）。不要改 `app_shell.dart`。
