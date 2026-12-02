#!/bin/bash
# 多音源架构 - 自动下载并安装 APK 脚本

ADB_PATH="/c/Users/Xzzz/AppData/Local/Packages/OpenAI.Codex_2p2nqsd0c76g0/LocalCache/Local/Android/Sdk/platform-tools/adb.exe"

echo "🔍 检查设备连接..."
"$ADB_PATH" devices

echo ""
echo "⏳ GitHub Actions 构建状态检查..."
echo "访问: https://github.com/XuBuYuan17/ZTMusic/actions"
echo ""
echo "📦 等待构建完成后，APK 会在 Artifacts 中"
echo ""
echo "⚠️  当前需要手动下载 APK，因为 GitHub Actions Artifacts 需要认证"
echo ""
echo "下载完成后，执行以下命令安装："
echo ""
echo "\"$ADB_PATH\" install -r /path/to/zheting-dev.apk"
echo ""
