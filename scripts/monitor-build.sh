#!/bin/bash
# 监控 GitHub Actions 构建并自动下载安装

ADB_PATH="/c/Users/Xzzz/AppData/Local/Packages/OpenAI.Codex_2p2nqsd0c76g0/LocalCache/Local/Android/Sdk/platform-tools/adb.exe"
REPO="XuBuYuan17/ZTMusic"
BRANCH="feature/multi-source-bilibili"

echo "🔍 多音源架构 - 构建监控"
echo "================================"
echo ""

# 检查设备
echo "✅ 设备状态："
"$ADB_PATH" devices | grep "device$" && echo "   设备已连接" || echo "   ⚠️  设备未连接"
echo ""

# 显示监控信息
echo "📦 GitHub Actions 状态："
echo "   仓库: $REPO"
echo "   分支: $BRANCH"
echo "   链接: https://github.com/$REPO/actions"
echo ""

# 获取最新构建状态
echo "⏳ 正在检查构建状态..."
BUILD_STATUS=$(curl -s "https://api.github.com/repos/$REPO/actions/runs?branch=$BRANCH&per_page=1" | grep -o '"status":"[^"]*"' | head -1 | cut -d'"' -f4)

if [ -z "$BUILD_STATUS" ]; then
    echo "   ℹ️  构建尚未开始（GitHub Actions 触发需要 1-2 分钟）"
    echo ""
    echo "💡 手动检查："
    echo "   访问: https://github.com/$REPO/actions"
else
    echo "   状态: $BUILD_STATUS"
fi

echo ""
echo "================================"
echo "📝 下一步操作："
echo ""
echo "1. 等待构建完成（~15-20 分钟）"
echo "2. 访问 Actions 页面下载 APK"
echo "3. 执行安装命令："
echo ""
echo "   \"$ADB_PATH\" install -r /path/to/zheting-dev.apk"
echo ""
echo "4. 启动应用："
echo ""
echo "   \"$ADB_PATH\" shell am start -n com.zheting.music.dev/.MainActivity"
echo ""
echo "5. 查看日志："
echo ""
echo "   \"$ADB_PATH\" logcat | grep -i zheting"
echo ""
