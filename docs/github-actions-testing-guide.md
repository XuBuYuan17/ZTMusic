# 多音源架构 - GitHub Actions 构建与测试指南

## 📦 已推送到 GitHub

**分支**：`feature/multi-source-bilibili`  
**GitHub 地址**：https://github.com/XuBuYuan17/ZTMusic/tree/feature/multi-source-bilibili  
**Pull Request**：https://github.com/XuBuYuan17/ZTMusic/pull/new/feature/multi-source-bilibili

**最新提交**：
```
c5adf53 feat(bilibili): complete frontend provider and Rust integration
8aa4575 feat(bilibili): add Rust backend foundation (WIP)
b4227c4 docs: update status - phase 1 基础架构 70% 完成
58f0e0d feat(multi-source): add source mappings DB and resolver
59cf13d feat(matcher): implement cross-platform song matching algorithm
56e7333 docs: multi-source architecture analysis and design
```

---

## 🔧 GitHub Actions 构建

### 1. 查看构建状态

访问 GitHub Actions 页面：
```
https://github.com/XuBuYuan17/ZTMusic/actions
```

或使用 GitHub CLI：
```bash
cd /d/Code/ZTmusic-lx
gh run list --branch feature/multi-source-bilibili
```

### 2. 等待构建完成

根据 `.github/workflows/build.yml`，推送到 `feature/*` 分支会触发：
- ✅ **Source checks**（源码检查）
- ✅ **Windows dev package**（Windows 开发包）
- ⏳ Android 构建（如果配置了）

预计时间：
- Source checks：~3-5 分钟
- Windows 构建：~10-15 分钟
- Android 构建：~15-20 分钟（如果启用）

---

## 📱 Android APK 安装步骤

### 方式 A：通过 GitHub Artifacts（推荐）

1. **下载 APK**：
   ```bash
   # 访问 Actions 页面
   https://github.com/XuBuYuan17/ZTMusic/actions
   
   # 找到最新的 build 运行
   # 下载 Artifacts 中的 Android APK
   ```

2. **通过 ADB 安装**：
   ```powershell
   # 检查设备连接
   adb devices
   
   # 安装 APK
   adb install -r path\to\zheting-dev.apk
   
   # 或者直接从下载目录
   adb install -r "$env:USERPROFILE\Downloads\zheting-dev.apk"
   ```

### 方式 B：直接安装（如果构建完成）

```powershell
# 1. 检查 ADB 连接
adb devices

# 应该看到类似输出：
# List of devices attached
# XXXXXXXX	device

# 2. 下载并安装
# （等待 GitHub Actions 完成后执行）
cd $env:USERPROFILE\Downloads
adb install -r zheting-dev.apk

# 3. 启动应用
adb shell am start -n com.zheting.music.dev/.MainActivity

# 4. 查看日志
adb logcat | Select-String -Pattern "zheting"
```

---

## 🧪 真机测试步骤

### 1. 基础功能验证

**测试网易云现有功能（零回归）**：
```
1. 打开应用
2. 登录网易云账号
3. 播放收藏的歌曲
4. 检查歌词、封面、播放控制
5. 检查播放历史记录

✅ 预期：所有功能正常，无回归
```

### 2. 音源设置检查

**查看音源管理**：
```
1. 进入设置页面
2. 查找"音源管理"部分
3. 检查是否有以下选项：
   - [✓] 网易云音乐
   - [ ] 哔哩哔哩（实验性）
   - [ ] 本地音乐

✅ 预期：可以看到音源列表，默认只启用网易云
```

### 3. Bilibili Provider 测试

**启用 B 站音源**：
```
1. 设置 → 音源管理
2. 勾选"哔哩哔哩（实验性）"
3. 调整优先级（可选）
4. 播放一首网易云歌曲
5. 观察是否自动匹配 B 站音源

⚠️ 注意：当前搜索 API 未完全实现，可能返回空结果
```

### 4. 数据库检查

**验证映射缓存**：
```
1. 播放几首歌曲
2. 进入设置 → 音源管理
3. 查看"已缓存"统计
4. 点击"清除音源匹配缓存"

✅ 预期：能看到统计信息，清除后重新匹配
```

---

## 🐛 调试与日志

### 查看应用日志

```powershell
# 实时日志
adb logcat | Select-String -Pattern "zheting|bilibili|source"

# 保存日志到文件
adb logcat | Select-String -Pattern "zheting" > zheting-test.log

# 清除旧日志
adb logcat -c
```

### 常见问题排查

**问题 1：APK 安装失败**
```powershell
# 卸载旧版本
adb uninstall com.zheting.music.dev

# 重新安装
adb install -r zheting-dev.apk
```

**问题 2：应用闪退**
```powershell
# 查看崩溃日志
adb logcat -b crash

# 查看应用特定日志
adb logcat -s zheting:V
```

**问题 3：Rust 编译错误**
```
访问 GitHub Actions 查看完整构建日志
检查 Rust 编译错误
修复后重新推送
```

---

## 📊 预期测试结果

### 阶段 1：编译验证 ✅
- [x] Rust 代码编译通过
- [x] TypeScript 类型检查通过
- [x] 源码检查（pnpm check）通过
- [x] 单元测试通过

### 阶段 2：功能验证 ⏳
- [ ] 网易云现有功能正常（零回归）
- [ ] 音源设置页面显示正确
- [ ] 数据库表创建成功
- [ ] SourceResolver 初始化成功

### 阶段 3：集成验证 ⏳
- [ ] Tauri Commands 注册成功
- [ ] Bilibili Provider 加载成功
- [ ] 游客身份获取成功
- [ ] WBI 签名正常工作

### 阶段 4：播放验证 ⏳（需完整搜索 API）
- [ ] 能搜索 B 站视频
- [ ] 能匹配并播放 B 站音源
- [ ] 匹配结果缓存正常
- [ ] 音源切换流畅

---

## 🚀 下一步行动

### 立即行动
1. ✅ 推送代码到 GitHub ✅
2. ⏳ 等待 GitHub Actions 构建（~15-20 分钟）
3. ⏳ 下载 APK
4. ⏳ ADB 安装到手机
5. ⏳ 真机测试

### 构建完成后
```powershell
# 假设 APK 在 Downloads 目录
cd $env:USERPROFILE\Downloads

# 安装
adb install -r zheting-dev.apk

# 启动
adb shell am start -n com.zheting.music.dev/.MainActivity

# 监控日志
adb logcat | Select-String -Pattern "zheting"
```

---

## 📝 测试清单

**必测项**：
- [ ] 应用启动正常
- [ ] 网易云登录正常
- [ ] 播放网易云歌曲正常
- [ ] 歌词显示正常
- [ ] 播放历史正常
- [ ] 设置页面打开正常

**多音源相关**：
- [ ] 能看到音源管理设置
- [ ] 能启用/禁用 B 站音源
- [ ] 数据库表创建成功
- [ ] SourceResolver 日志正常

**已知限制**：
- ⚠️ B 站搜索 API 未完整实现（返回空列表）
- ⚠️ 封面图片使用占位 URL
- ⚠️ 需要后续完善搜索功能

---

**构建监控地址**：https://github.com/XuBuYuan17/ZTMusic/actions

等待构建完成后，我会帮你下载并通过 ADB 安装！
