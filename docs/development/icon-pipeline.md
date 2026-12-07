# 图标生成与验收

唯一源文件：`public/icon.png`（README 认可的原始透明 Logo）。不重绘、不裁剪、不填充镂空。执行 `node scripts/sync-icons.mjs` 同步 favicon 和 Tauri 源文件，再调用锁定的 Tauri CLI 生成平台资源；`--check` 仅检查三个源 PNG 字节一致。

当前审计（alpha ≥128 的主体边界）：512 原图 75.8% × 88.9%；Windows ICO 256 75.8% × 89.1%；macOS ICNS 512 75.8% × 88.9%；仓库 Android 普通 192 图标 63% × 74%。这些是仓库资源，不是实际安装截图。

Android 构建先运行 Tauri icon，再复制 adaptive XML：保留白色背景与原始 zt_portrait，前景四边按实际图层边界内缩 26%，相当于 108dp 图层上的 51.84dp 原画布。审计验证 alpha≥128 主体在中心直径 66dp 的圆形安全区内。普通 PNG 和 adaptive 前景是不同路径，仍需真机验收。

Windows 云端构建前由 scripts/windows-icon.py 生成含 16/24/32/48/64/128px BGRA + AND 遮罩及 256px PNG 的透明 ICO，逐帧验证像素往返。源 Logo 不改变。EXE 审计要求实际应用至少一个图标组与生成 ICO 完全匹配；这不能证明 Windows Shell 缓存已经更新。

## 云端验证

沿用 Build Installers，选择对应开发分支，勾选 Windows 或 Android。下载同一次运行的 icon-audit-windows / icon-audit-android artifact：comparison.png 是等画布尺寸的深浅底对照；report.json 包含实际像素 SHA、alpha 统计和边界；Android 同时保存编译后 manifest / resources / adaptive XML。Windows 提取应用 exe 和 NSIS 安装器的 RT_GROUP_ICON / RT_ICON，不依赖 Windows Shell 缓存。Windows 审计失败将阻止安装包上传；Android 提取失败仍给出 warning。source-check 校验源资源。

macOS 目前无自动打包任务。以后可以用 `python scripts/icon-audit.py --output icon-audit/macos --macos-app /path/to/zheting.app` 检查实际 bundle Info.plist 指向的 ICNS（需 Pillow）。网页通过实际 favicon 请求核验。对照实际安装界面前不能宣称问题彻底修复。
