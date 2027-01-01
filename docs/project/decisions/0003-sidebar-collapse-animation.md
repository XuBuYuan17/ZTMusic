# DEC-0003 侧栏折叠做平滑宽度过渡

- 状态：采纳，已实现（2027-01-01）
- 背景：旧实现为宽度瞬切 + 标签 `display:none`，收起时宽度突然跳变，无动画；旧文档曾明确“侧栏不做 width 动画”。
- 决定：`src/styles/shell.css` 侧栏宽度在 `--sidebar-w`/`--sidebar-collapsed-w` 间做 `--dur-slow --ease-out-expo` 过渡；标签改淡出（展开 80ms 延迟淡入）；导航项用对称 padding 让图标原位收拢；分组标题高度/边距/分隔线同步过渡；`player-bar.css` 的 `left` 同步过渡；`design-system.test.js` 守卫改为要求平滑过渡、禁止折叠 `display:none`。
- 影响：宽度过渡逐帧布局一次（仅侧栏一处），iframe/低端设备需真机目视确认；旧 `ui-design.md` 该条已过时（T-008）。
