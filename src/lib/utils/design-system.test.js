/**
 * 设计系统守卫：
 * Run: node src/lib/utils/design-system.test.js
 *
 * 1. 间距令牌必须落在 4px 基准步进
 * 2. 动效/焦点/安全区令牌必须存在（design-system.css 与 motion tokens 依赖它们）
 * 3. 桌面五档密度、24 栏栅格、hover 隔离、reduced-motion 兜底不能被删
 * 4. 侧栏折叠宽度必须平滑过渡；移动抽屉关闭时 visibility 延迟到滑出结束
 */
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const root = new URL('../../../', import.meta.url)
const read = rel => readFile(new URL(rel, root), 'utf8')
const appCss = await read('src/app.css')
const designCss = await read('src/styles/design-system.css')
const shellCss = await read('src/styles/shell.css')
const mobileCss = await read('apps/mobile/src/styles/app-mobile.css')
const mainJs = await read('src/main.js')
const manifest = await read('scripts/maintenance/css-files.mjs')

const spaces = [...appCss.matchAll(/--space-\d+:\s*(\d+)px/g)].map(m => Number(m[1]))
assert.ok(spaces.length >= 8, `应至少声明 8 个间距令牌，实际 ${spaces.length}`)
assert.deepEqual(spaces.filter(px => px % 4 !== 0), [], `间距令牌必须是 4px 的倍数：${spaces.join(', ')}`)

for (const token of ['--ease-out-expo', '--ease-spring-soft', '--ease-exit', '--focus-ring-width', '--focus-ring-offset', '--focus-ring-color', '--safe-bottom', '--content-max', '--content-gutter']) {
  assert.ok(appCss.includes(`${token}:`), `app.css 缺少设计令牌 ${token}`)
}
assert.match(appCss, /--motion-press-scale:\s*\.97/, '按压缩放收敛到 .97，避免压缩过猛')

for (const width of ['1600px', '1279px', '1119px', '899px']) {
  assert.ok(designCss.includes(`@media (min-width: ${width})`) || designCss.includes(`@media (max-width: ${width})`), `design-system.css 缺少桌面档位 ${width}`)
}
assert.ok(designCss.includes('--grid-columns: 24'), '桌面主栅格必须是 24 栏')
assert.ok(designCss.includes('repeat(var(--grid-columns), minmax(0, 1fr))'), '信息流应消费 24 栏栅格令牌')
assert.ok(/@media \(hover: hover\)/.test(designCss), '新增 hover 动效必须包在 hover 媒体查询里')
assert.match(mainJs, /import '\.\/styles\/design-system\.css'/, 'main.js 必须静态导入 design-system.css')
assert.ok(manifest.includes("'src/styles/design-system.css'"), 'css-files.mjs 必须登记 design-system.css')
assert.match(appCss, /@media \(prefers-reduced-motion: reduce\)\s*\{\s*\*, \*::before, \*::after/, 'app.css 需要全局 reduced-motion 兜底')

assert.match(shellCss, /\.sidebar\s*\{[^}]*transition:[^}]*width/, '侧栏折叠需要平滑过渡宽度')
assert.doesNotMatch(shellCss, /\.sidebar\.collapsed\s*\{[^}]*display:\s*none/, '折叠侧栏不得用 display:none 瞬切')
assert.match(mobileCss, /visibility 0s linear 280ms/, '移动抽屉 visibility 必须延迟到滑出结束再隐藏，避免关闭闪断')
assert.match(await read('src/lib/app/motion-tokens.ts'), /tabEasing:/, '移动 tab 切换需要独立缓动曲线')

console.log('design system self-check: spacing, motion tokens, desktop tiers and hover/reduced-motion guards passed')
