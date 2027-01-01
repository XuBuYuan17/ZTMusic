import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [pc, mobile, feedback] = await Promise.all([
  'src/lib/components/PCPlayer.svelte',
  'apps/mobile/src/components/AppleMusicPlayer.svelte',
  'src/lib/composables/useSurfaceMenuMessage.svelte.ts',
].map(read))

for (const [platform, shell] of [['desktop', pc], ['mobile', mobile]]) {
  assert.match(shell, /const menuFeedback = useSurfaceMenuMessage\(\)/, platform + ' player shares menu feedback lifecycle')
  assert.match(shell, /const showMenuMessage = menuFeedback\.show/, platform + ' player reuses one announcement callback')
  assert.match(shell, /message=\{menuFeedback\.value\}/, platform + ' menu renders shared reactive status')
  assert.doesNotMatch(shell, /let menuMessage = \$state|function showMenuMessage\(/, platform + ' player has no duplicate status timer')
}
assert.match(pc, /menuFeedback\.clear\(\)/, 'desktop opening a menu still clears old feedback')
assert.match(mobile, /onToast=\{menuFeedback\.setPersistent\}/, 'mobile secondary sheet keeps persistent status until next update')
assert.match(feedback, /clearTimeout\(timer\)/, 'new messages invalidate old timeout')
assert.match(feedback, /function show\(text: string\)[\s\S]*cancelTimer\(\)[\s\S]*value = text/, 'new feedback replaces previous timer')
assert.match(feedback, /if \(value === text\) value = ''/, 'expiration cannot clear unrelated status')
assert.match(feedback, /onDestroy\(cancelTimer\)/, 'unmount cancels callbacks for detached player shells')

console.log('Shared player feedback timers and platform-specific panel behavior passed')
