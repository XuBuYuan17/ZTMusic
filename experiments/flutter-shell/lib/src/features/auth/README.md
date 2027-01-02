# auth 页（Flutter 实验壳）

- `LoginPage({Key? key, bool isMobile = false, VoidCallback? onBack})` — ConsumerStatefulWidget；手机号 / 邮箱 / 二维码分段切换、验证码倒计时、协议勾选（未勾选禁用登录）。真实核可用时二维码用 `/login/qr/create?qrimg=true` 的 base64 图渲染，轮询 800/801/802/803，803 保存 cookie 并刷新 `accountProvider`；无核时保持演示占位。
- `ProfilePage({Key? key, bool isMobile = false, VoidCallback? onBack})` — StatelessWidget；渐变头像 + 昵称/Lv.9/标签、统计三列、快捷入口网格，点击以 SnackBar 占位。
- 登录页复用 `../settings/settings_kit.dart` 的 `SettingsPrimaryButton`；样式对齐 `library_page.dart` 的卡片与网格。

接入方式：从侧边栏或资料库头像入口进入 `ProfilePage`，未登录时进入 `LoginPage`；传 `isMobile` 与 `onBack`。
