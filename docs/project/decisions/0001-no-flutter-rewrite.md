# DEC-0001 不做 Flutter 重写

- 状态：采纳（2027-01-01）
- 背景：`experiment/flutter-ui` 于 12-30~31 两日新增约 9.8 万行独立 Flutter 壳（`experiments/flutter-shell`，自带复制的 Rust core），真实播放/数据/同步未接线，与现有 Tauri 2 + Svelte 5 应用并行会分裂。
- 决定：继续原版方案（Tauri 2 + Svelte 5 + Rust，`src-tauri`），不再推进 Flutter 分支；ZT 需求基于 DEV 处理。
- 影响：Flutter 实验分支不合并；`experiments/` 残留未跟踪目录不进入 DEV。
