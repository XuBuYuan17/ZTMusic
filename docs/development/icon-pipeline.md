# 图标生成与验收

唯一源文件：`public/icon.png`（README 认可的原始透明 Logo）。不重绘、不裁剪、不填充镂空。执行 `node scripts/sync-icons.mjs` 同步 favicon 和 Tauri 源文件，再调用锁定的 Tauri CLI 生成平台资源；`--check` 仅检查三个源 PNG 字节一致。

当前审计（alpha ≥128 的主体边界）：512 原图 75.8% × 88.9%；Windows ICO 256 75.8% × 89.1%；macOS ICNS 512 75.8% × 88.9%；仓库 Android 普通 192 图标 63% × 74%。这些是仓库资源，不是实际安装截图。

Android 构建先运行 Tauri icon，再由 configure-android-startup.mjs 复制自定义 adaptive XML：白色 zt_launcher_background、80dp 前景和原始 zt_portrait。因此普通 PNG 和 adaptive 前景不是同一显示路径。Android Launcher 的遮罩和主题化不能由 PNG 保证。暂不更改遮罩、底色或安全区，待 APK 证据与真机效果确认。

## 云端验证

沿用 Build Installers，选择对应开发分支，勾选 Windows 或 Android。下载同一次运行的 icon-audit-windows / icon-audit-android artifact：comparison.png 是等画布尺寸的深浅底对照；report.json 包含实际像素 SHA、alpha 统计和边界；Android 同时保存编译后 manifest / resources / adaptive XML。Windows 提取应用 exe 和 NSIS 安装器的 RT_GROUP_ICON / RT_ICON，不依赖 Windows Shell 缓存。审计提取错误会给出 warning，不能当作视觉通过；安装包仍可用于手工验收。source-check 校验源资源。

macOS 目前无自动打包任务。以后可以用 `python scripts/icon-audit.py --output icon-audit/macos --macos-app /path/to/zheting.app` 检查实际 bundle Info.plist 指向的 ICNS（需 Pillow）。网页通过实际 favicon 请求核验。对照实际安装界面前不能宣称问题彻底修复。
