# 应用图标生成与验收

原始 Logo `public/icon.png` 保持不变，作为图标生成源；README 展示打包使用的应用母版 `public/app-icon.png`。独立应用母版为 `public/app-icon.png`（1024×1024、224px 白色圆角、真透明外角），Tauri `src-tauri/icons/icon.png` 与母版一致，favicon 为 128px 衍生资源。

使用 Python 3.12、Pillow 11.3.0 和锁定的 Tauri CLI：
```sh
python -m pip install Pillow==11.3.0
node scripts/sync-icons.mjs
node scripts/sync-icons.mjs --check
python scripts/icon-audit.py --output icon-audit/source
```
生成器裁去 alpha=0 的原始留白，基于每一行非透明像素的外端点和圆角矩形的欧氏距离求最大安全比例，以 94% 长边为目标，允许小幅光学居中。实际重采样后重新检查全部 alpha>0 轮廓到边缘的距离（至少 24px）；绝不裁切、拉伸、添加阴影或重绘 Logo。输出 JSON 中包含实际占比、最小距离和原始 SHA256。Android 自适应图标使用独立的透明前景和系统白色背景，Logo 适配 108dp 图层的中心 66dp 安全圆；系统决定最终遮罩。旧版圆形图标单独计算圆形安全范围。

Windows ICO 包含 16/24/32/48/64/128px BGRA + AND mask 和 256px PNG，逐帧核验像素。审计生成 comparison.png 和 windows-native-sizes.png（深浅背景下 16/32/48/256px 原尺寸对照）及 report.json；实际 EXE 审计保留原有 PE 资源检查。真实桌面与任务栏还需安装测试及排除 Windows 图标缓存。macOS、Android 也需要真机验收。UI 专用生成工作流仅在 UI 分支提交衍生资源，绝不改 README 或原图。
