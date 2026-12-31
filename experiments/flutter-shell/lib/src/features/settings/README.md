# settings 子页（Flutter 实验壳）

- `AppearanceSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — ConsumerWidget；主题模式写入 `themeModeProvider`，布局/歌词字号/动态效果为本地演示状态。
- `PlaybackSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — ConsumerStatefulWidget；播放开关与音质偏好（自绘单选）均为本地状态。
- `AudioSourceSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatefulWidget；音源开关本地状态，LX 自定义音源用箭头占位。
- `SyncSettingsPage({super.key, bool isMobile = false, VoidCallback? onBack})` — `ConsumerStatefulWidget`；`syncEnabledProvider` 为真时渲染真实卡（`ValueListenableBuilder` 跟 `syncSchedulerProvider` 的 `SyncSchedulerState`，「立即同步」调 `flushNow(userId)`，失败变「重试」，进页面 `refreshStatus`），为假时退回原来的本地转圈 2 秒变「已完成」演示；下方常驻 `DevicePairingCard`（`features/sync/device_pairing.dart`）。
- `GeneralSettingsPage` / `DataSettingsPage` / `AdvancedSettingsPage` / `AboutSettingsPage` / `AndroidSettingsPage` — 后补的五个子页，签名同为 `{super.key, isMobile, onBack}`：通用（语言 / 默认页 / 布局 / 自启动，全演示状态）；数据与账号（登录与邀请码注册表单、跨设备同步开关，核支持同步时真实调 PocketBase 并写同步会话，`syncAccountProvider.notifier.logout()` 走这里；另含清除播放历史等操作行，读 `syncAccountProvider`）；高级（API 后端、接口缓存、`cache_limit_mb`、诊断入口 + 内嵌 `PlaylistGroupsManager` 本地增删改名）；关于（版本号取自 `pubspec.yaml`，检查更新与外链占位）；Android 功能（桌面歌词 / 悬浮窗权限状态机、底栏样式，只切本地状态）。
- 共用组件在 `settings_kit.dart`：`SettingsCard`、`SettingsSectionTitle`、`SettingsSwitchRow`、`SettingsRadioDot`、`SettingsPrimaryButton`。

接入现状：`pages/settings_page.dart` 已有 L4 子导航（`_SettingsSub` 状态切换，`_openSub` / `_closeSub`，返回时清空子页状态），统一传 `isMobile` 与 `onBack`；`app_shell.dart` 未被改动。
