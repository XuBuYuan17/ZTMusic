/**
 * 架构预算守卫（棘轮）：给重构装一个只许变小、不许变大的刻度。
 *
 * - 单文件行数超过 400 必须登记在 LEGACY_BIG_FILES，而且不许比登记时更长；
 *   新代码请开新模块，别接着往巨型文件里塞。
 * - 底部面板的手写样板（m-sheet-handle）只许减少：新面板一律走 ui/MobileSheet.svelte。
 * - 页面/组件直连 api/client.ts 的数量只许减少：新代码走 music/service 门面。
 * - 全局 CSS 总行数不许再涨。
 *
 * Run: node scripts/architecture-budget.test.mjs
 * Status code: 0 = pass, 1 = fail.
 */
import assert from 'node:assert/strict'
import { readdir, readFile } from 'node:fs/promises'
import { relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(fileURLToPath(new URL('..', import.meta.url)))

const MAX_FILE_LINES = 400
/** 存量巨型文件：数字是当前行数，只许往下改。拆完就从这里删掉。 */
const LEGACY_BIG_FILES = {
  'src/lib/stores/player.svelte.ts': 1440,
  'src/lib/pages/pc/Library.svelte': 984,
  'src/lib/stores/router.svelte.ts': 837,
  'src/lib/components/AppleMusicPlayer.svelte': 820,
  'src/lib/components/messages/ChatDialog.svelte': 794,
  'src/lib/pages/SearchPage.svelte': 640,
  'src/lib/components/SongContextMenu.svelte': 636,
  'src/lib/player/url-resolver.ts': 596,
  'src/lib/components/PlaylistHero.svelte': 584,
  'src/lib/components/QueuePanel.svelte': 584,
  'src/lib/components/PlayerSecondarySheet.svelte': 525,
  'src/lib/components/SongContextStrip.svelte': 517,
  'src/App.svelte': 516,
  'src/lib/components/messages/MessageList.svelte': 508,
  'src/lib/app/mobile-navigation-motion.ts': 475,
  'src/lib/components/AndroidPlayerSettings.svelte': 474,
  'src/lib/pages/PlaylistPage.svelte': 471,
  'src/lib/components/LoginOverlay.svelte': 454,
  'src/lib/components/MobileApp.svelte': 446,
  'src/lib/components/SongList.svelte': 436,
  'src/lib/components/SourcePluginSettings.svelte': 435,
  'src/lib/db/cache.ts': 422,
  'src/lib/pages/LocalMusicPage.svelte': 397,
}
/** 手写底部面板的剩余数量（迁移到 ui/MobileSheet.svelte 后递减，外壳本身不算） */
const MAX_HAND_ROLLED_SHEETS = 7
/** 页面/组件直连 api/client.ts 的上限 */
const MAX_CLIENT_IMPORTERS = 18
/** src 下 CSS 总行数上限（含组件内/全局样式） */
const MAX_CSS_LINES = 10401

async function walk(directory) {
  const entries = await readdir(directory, { withFileTypes: true })
  const files = await Promise.all(entries.map(entry => {
    const path = resolve(directory, entry.name)
    return entry.isDirectory() ? walk(path) : [path]
  }))
  return files.flat()
}

const files = (await walk(resolve(root, 'src'))).filter(path => /\.(?:ts|svelte|js)$/.test(path) && !/\.test\./.test(path))
const source = new Map()
for (const path of files) source.set(relative(root, path).replaceAll('\\', '/'), await readFile(path, 'utf8'))
const lineCount = text => text.split('\n').length

// CSS 单独走一遍：files 只收代码文件（.css 混进去会把「单文件行数」误判到样式上）
const cssFiles = (await walk(resolve(root, 'src'))).filter(path => path.endsWith('.css'))
let cssTotal = 0
const cssBroken = []
for (const path of cssFiles) {
  const text = await readFile(path, 'utf8')
  cssTotal += lineCount(text)
  if (/^[ \t]*\{[ \t]*$/m.test(text)) cssBroken.push(relative(root, path).replaceAll('\\', '/'))
}

let failed = 0
function check(name, run) {
  try {
    run()
    console.log(`ok   ${name}`)
  } catch (error) {
    failed++
    console.error(`FAIL ${name}: ${error instanceof Error ? error.message : String(error)}`)
  }
}

check('巨型文件不再变大', () => {
  for (const [path, budget] of Object.entries(LEGACY_BIG_FILES)) {
    const text = source.get(path)
    assert.ok(text, `${path} 已不存在，请从 LEGACY_BIG_FILES 删掉这条`)
    const lines = lineCount(text)
    assert.ok(lines <= budget, `${path} 涨到 ${lines} 行（预算 ${budget}）：新逻辑请拆到新模块`)
  }
})

check('新文件不超过行数上限', () => {
  const overBudget = [...source]
    .filter(([path, text]) => !(path in LEGACY_BIG_FILES) && lineCount(text) > MAX_FILE_LINES)
    .map(([path, text]) => `${path} (${lineCount(text)})`)
  assert.deepEqual(overBudget, [], `超过 ${MAX_FILE_LINES} 行且未登记：${overBudget.join(', ')}`)
})

check('底部面板样板只减不增', () => {
  const handRolled = [...source]
    .filter(([path, text]) => path !== 'src/lib/components/ui/SheetHandle.svelte' && text.includes('class="m-sheet-handle"'))
    .map(([path]) => path)
  assert.ok(handRolled.length <= MAX_HAND_ROLLED_SHEETS, `还有 ${handRolled.length} 个面板手写抓手（上限 ${MAX_HAND_ROLLED_SHEETS}）：${handRolled.join(', ')}`)
  assert.ok(source.get('src/lib/components/ui/MobileSheet.svelte')?.includes('<SheetHandle'), 'MobileSheet 必须使用统一抓手')
  assert.ok(source.get('src/lib/components/ui/SheetHandle.svelte')?.includes('class="m-sheet-handle"'), 'SheetHandle 必须提供统一抓手')
  for (const migrated of ['src/lib/components/SettingSelect.svelte', 'src/lib/components/PlaylistActionSheet.svelte', 'src/lib/components/PlaylistSortSheet.svelte', 'src/lib/pages/LocalMusicPage.svelte']) {
    assert.ok(source.get(migrated)?.includes('<MobileSheet'), `${migrated} 应使用 ui/MobileSheet.svelte`)
  }
})

check('页面不再直接连 api/client', () => {
  const importers = [...source]
    .filter(([path, text]) => /^src\/lib\/(?:pages|components)\//.test(path) && /from '[^']*api\/client\.ts'/.test(text))
    .map(([path]) => path)
  assert.ok(importers.length <= MAX_CLIENT_IMPORTERS, `直连 api/client 的文件涨到 ${importers.length}（上限 ${MAX_CLIENT_IMPORTERS}）：${importers.join(', ')}`)
})

check('CSS 总行数不再增长', () => {
  assert.ok(cssTotal <= MAX_CSS_LINES, `CSS 涨到 ${cssTotal} 行（上限 ${MAX_CSS_LINES}）：先删死样式再加新的`)
})

check('CSS 没有空选择器', () => {
  // 批量改 CSS 的脚本偶尔会留下「没有选择器的 {」，浏览器直接整份样式作废，构建才报错
  const broken = cssBroken
  assert.deepEqual(broken, [], `这些文件里有空选择器：${broken.join(', ')}`)
})

console.log(`\narchitecture budget: ${failed ? `${failed} 项超预算` : '所有预算内'}`)
process.exitCode = failed ? 1 : 0
