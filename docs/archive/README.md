# 归档文档说明

本目录包含历史审计记录、临时研究笔记和技术细节文档，作为参考保留但**不代表当前状态**。

---

## 文档类型

### 历史审计

- `2026-08-04-code-audit.md` — 代码审计记录

### 页面与模块研究

- `page-inventory.md` — 页面清单
- `page-audit-f05.md` — 页面审计
- `page-state.md` — 页面状态
- `explore-modules.md` — 探索模块
- `profile-modules-gaps.md` — 资料模块差距
- `home-library-request-overlap.md` — 首页资料请求重叠
- `native-shared-pages-review.md` — 原生共享页面审查

### 功能研究

- `multi-source-research.md` — 多音源改造研究（上游 BBPlayer / Bili Music）
- `lx-custom-sources.md` — LX 自定义音源技术细节
- `playback-source-plugins.md` — 播放源插件研究
- `capability-matrix.md` — 能力矩阵
- `playlist-pilot-acceptance.md` — 歌单试点验收
- `session-summary.md` — 会话总结

### Android 技术细节

- `android-build-technical.md` — Android APK 云端构建（原 `android-build.md`）
- `android-native-technical.md` — Android 原生播放接入与验收（原 `android-native.md`）
- `android-startup-technical.md` — Android 启动链路（原 `android-startup.md`）
- `android-device-test.md` — Android 真机手工测试记录
- `android-live-preview.md` — Android 实时预览

### 移动端 UI 研究

- `mobile-layout-check.md` — 移动端布局检查
- `mobile-navigation.md` — 移动端导航
- `mobile-ui-motion-plan.md` — 移动端 UI 动效计划
- `mobile-player-motion.md` — 移动端播放器动效

### 其他

- `device-pairing.md` — 设备配对
- `shared-settings.md` — 共享设置

---

## 使用说明

⚠️ **这些文档是历史快照，可能已过期**：

- 代码已变化，文档中的文件路径、API、实现细节可能不再准确
- 临时研究结论已被正式实现替代
- 审计记录反映的是当时状态，不代表当前验收结果

**查找当前文档**：

- 用户指南 → `docs/guides/`
- 开发文档 → `docs/development/`
- 设计文档 → `docs/design/`
- 文档导航 → `docs/README.md`

---

## 保留原因

1. **技术决策上下文**：记录为什么选择某种方案
2. **上游研究参考**：BBPlayer、Bili Music 等项目的调研
3. **真机测试记录**：Android 验收的具体问题与修复
4. **历史审计追溯**：代码质量变化轨迹

---

## 更新记录

- **2026-09-29**：文档重构，临时文档归档
  - 29 个文档 → 分层结构（user / developer / design）
  - 临时审计文档移至 `archive/`
  - Android 相关合并为 `guides/android.md`
  - 多音源研究合并为 `guides/multi-source.md`
