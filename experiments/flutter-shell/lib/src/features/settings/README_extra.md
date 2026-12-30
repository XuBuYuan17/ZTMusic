# 剩余分类子页（补充说明，未改动任何已有文件）

- `GeneralSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatefulWidget；语言 / 启动默认页面 / 布局模式（`definitions.ts` 的 `general` 三项）+ 开机自启动、托盘、桌面歌词恢复占位。
- `DataSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatefulWidget；对照 `ZtAccountSettings` / `ZtAccountForm`（同步服务器、邮箱、密码、邀请码与原文校验文案）、跨设备同步开关与状态、清除播放历史 / 接口缓存 / 导出 / 配对 / 会员 / 登录状态操作行。
- `AdvancedSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatefulWidget；API 后端地址、持久数据缓存容量、接口与持久缓存清除、诊断日志开关、播放诊断与界面性能采样入口、`MobileDockSettings` 占用说明、`PlaylistGroupsSettings` 本机增删改名。
- `AndroidSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatefulWidget；对照 `AndroidPlayerSettings`（桌面歌词权限状态机、交互方式、透明度 / 字号 / 字体、蓝牙与灵动岛歌词、原生播放器与通知等开关）与 `MobileDockSettings`（底栏样式、图标文字、最多 4 个导航图标）。
- `AboutSettingsPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatefulWidget；对照 `about` 分组与 `AboutPage.svelte`：版本、检查更新、项目主页、开源许可（`showLicensePage`）、技术栈、贡献者、作者的话、免责声明。

建议接入方式（在 `lib/src/pages/settings_page.dart` 内合并，本实验不代改）：`_SettingsSub` 增加 `general, data, advanced, android, about`；`_subPage()` 的 switch 每例补 `return GeneralSettingsPage(isMobile: mobile, onBack: _closeSub);`；入口卡片按现有写法追加 `_navRow(c, Icons.settings_outlined, '通用', () => _openSub(_SettingsSub.general))` 并用 `Divider(height: 1, color: c.divider)` 分隔；`android` 项建议只在 `Theme.of(context).platform == TargetPlatform.android` 时显示，其余分类在手持端与桌面端都露出。
