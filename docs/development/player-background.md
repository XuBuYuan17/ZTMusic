# 歌词页氛围背景

PC 与移动外壳共用 `PlayerBackground`，并保留资料库个人卡片复用。仅保留融合后的单一封面取色氛围层（不再提供多预设切换）：

- **纯 CSS 合成层**：五场同色系封面色场（`.ambient-field`）配合暗房径向暗角（`.ambient-veil`），在黑胶主题（`.vinyl-theme`）下叠加缓慢旋转的锥形高光（`.ambient-sheen`）；不做实时全屏 Canvas 重绘、WebGL 或大半径动态 `blur`。
- **防闪烁边界（Android / 移动端）**：移动端浅色主题保持 `var(--bg)` 浅底（`.ambient-background` 与 `.ambient-layer` 置透明，`.ambient-layer.active` 降为半透明浅色晕染，`.ambient-veil` 改为浅色暗角），避免展开/收起时出现白黑底色跳变，同时保证 `filter: invert(1)` 后的深色控件对比度。手势过渡（`.surface-transitioning` / `[data-player-mode-moving]`）、页面隐藏和 `prefers-reduced-motion` 期间暂停背景动效。
- **取色与设置**：Palette 使用 48×48 低分辨率取样、透明像素过滤、OKLab 距离选色、24 项 LRU 缓存及并发合并。播放器主题菜单中通过 `BackgroundSettings` 切换 `off`（静止）/ `slow`（舒缓，默认）/ `full`（动态）；历史 `player_background` 键继续归一化为 `aurora`。
- 桌面播放器与移动端继续禁用封面和唱片外部阴影，唱片内部纹理独立保留。无新增依赖和工作流。
