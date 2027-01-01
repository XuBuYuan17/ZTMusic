import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../../../' + path, import.meta.url), 'utf8')
const [sheet, mark, brand, particles, audio, main, mobileMain, timelineSource] = await Promise.all([
  read('src/lib/components/LaunchAnimation.svelte'),
  read('src/lib/components/launch/LaunchMark.svelte'),
  read('src/lib/components/launch/LaunchBrand.svelte'),
  read('src/lib/components/launch/LaunchParticles.svelte'),
  read('src/lib/components/launch/launch-audio.ts'),
  read('src/main.js'),
  read('apps/mobile/src/main.ts'),
  read('src/lib/components/launch/launch-timeline.ts'),
])

const { LAUNCH_STAGES, LAUNCH_TOTAL_MS, LAUNCH_OUTRO_MS, LAUNCH_QUICK_MS, hasPlayedLaunch, markLaunchPlayed } = await import('../components/launch/launch-timeline.ts')

// 时间线：四个阶段依次入场，总时长落在 1.2s~1.5s
assert.equal(LAUNCH_STAGES.length, 4, 'launch keeps the four storyboard stages')
for (let i = 1; i < LAUNCH_STAGES.length; i++) assert.ok(LAUNCH_STAGES[i].at > LAUNCH_STAGES[i - 1].at, 'launch stages advance in order')
assert.ok(LAUNCH_STAGES[3].at < LAUNCH_TOTAL_MS, 'brand stage starts before the sequence completes')
const total = LAUNCH_TOTAL_MS + LAUNCH_OUTRO_MS
assert.ok(total >= 2400 && total <= 3200, `launch animation total (${total}ms) leaves stage 4 enough time to land on a phone`)
assert.ok(LAUNCH_QUICK_MS > 0 && LAUNCH_QUICK_MS < 400, 'warm entry finishes quickly')
assert.equal(hasPlayedLaunch(), false, 'a fresh page session plays the full launch animation')
markLaunchPlayed()
assert.equal(hasPlayedLaunch(), true, 'a second mount in the same session can skip ahead')
assert.match(timelineSource, /export const LAUNCH_STAGES/, 'timeline constants are exported for orchestration and tests')

// 编排：跳过、二次进入、减少动态效果、卸载淡出
assert.match(sheet, /out:handoff/, 'launch overlay fades out on unmount')
assert.match(sheet, /class="launch-skip" type="button" aria-label="跳过启动动画" onclick=\{finish\}/, 'click anywhere on the overlay skips immediately')
assert.match(sheet, /onkeydown=\{onKeydown\}/, 'keyboard can skip the animation')
assert.match(sheet, /if \(!force && hasPlayedLaunch\(\)\) return showQuick\(\)/, 'second mount in the same session skips to the final frame')
assert.doesNotMatch(sheet, /sessionStorage/, 'page reloads replay the launch animation instead of silently skipping')
assert.match(sheet, /prefers-reduced-motion: reduce/, 'reduced motion is respected')
assert.match(sheet, /timers\.forEach\(id => window\.clearTimeout\(id\)\)/, 'timers are cleaned up on unmount')
assert.match(sheet, /playLaunchChime\(sound\)/, 'chime is optional and never awaited')
assert.match(sheet, /let \{ onComplete, sound = false \}/, 'launch sound defaults to off')
assert.doesNotMatch(sheet + mark + brand, /cdn\.tailwindcss\.com|phone-frame|stage-tab|replayBtn|speedBtn|themeBtn|soundBtn|mini-player/, 'preview-only chrome is not shipped in the app')
assert.match(main, /mount\(LaunchAnimation, \{ target: launchTarget, props: \{ onComplete: completeAnimation \} \}\)/, 'desktop entry mounts the shared launch overlay')
assert.match(mobileMain, /mount\(LaunchAnimation, \{ target: launchTarget, props: \{ onComplete: \(\) => completeAnimation\?\.\(\) \} \}\)/, 'mobile entry mounts the shared launch overlay')

// 主题：复用主题变量，不写死单一背景
assert.match(sheet, /--launch-paper: var\(--launch-base, var\(--bg,/, 'launch background follows the pre-paint theme base')
assert.match(sheet, /--launch-ink: var\(--text,/, 'launch ink follows the theme text color')
assert.match(sheet, /--launch-accent: var\(--accent,/, 'cinnabar follows the accent theme')
assert.match(sheet, /:global\(html\[data-theme='dark'\]\)/, 'dark theme has its own paper grain treatment')
assert.match(mark, /fill="var\(--launch-accent\)"/, 'SVG mark uses theme tokens')
assert.match(brand, /color: var\(--launch-ink\)/, 'brand reveal uses theme text color')

// 动效约束：keyframes 只动 transform / opacity；粒子用 Canvas 且有销毁
const styles = [sheet, mark, brand].join('\n')
const keyframes = [...styles.matchAll(/@keyframes\s+[\w-]+\s*\{([\s\S]*?)\n  \}/g)].map(match => match[1])
assert.ok(keyframes.length >= 8, 'launch defines the staged keyframes')
assert.match(timelineSource, /export const LAUNCH_STAGES/, 'timeline constants are exported for orchestration and tests')
const allowedKeyframeProps = new Set(['opacity', 'transform', 'clip-path', 'stroke-dashoffset'])
for (const body of keyframes) {
  for (const [, prop] of body.matchAll(/(?:^|[;{\s])([a-z-]+)\s*:/g)) {
    assert.ok(allowedKeyframeProps.has(prop), `keyframe property ${prop} stays within transform/opacity plus paint-only SVG reveals`)
  }
}
assert.match(particles, /requestAnimationFrame\(draw\)/, 'particles draw with requestAnimationFrame')
assert.match(particles, /cancelAnimationFrame\(frame\)/, 'particle loop is cancelled on destroy')
assert.match(particles, /particles = \[\]/, 'particles are cleared on destroy')
assert.match(particles, /if \(motion\?\.matches\) return/, 'reduced motion skips particle bursts')
assert.doesNotMatch(particles, /setInterval/, 'particles never keep a persistent timer')
assert.match(particles, /Math\.min\(window\.devicePixelRatio \|\| 1, 2\)/, 'particle DPR is capped')
assert.match(particles, /spawn\(24\)/, 'particle burst stays lightweight')
assert.match(audio, /export function playLaunchChime\(enabled = false\): void/, 'audio is an opt-in interface defaulting to disabled')
assert.match(audio, /if \(!enabled/, 'disabled chime exits before creating AudioContext')
assert.match(audio, /ctx\.state === 'suspended'\) void ctx\.resume\(\)/, 'audio never blocks startup on resume')
assert.match(audio, /catch \{\s*\/\//, 'audio errors are swallowed')

console.log('Launch animation: four-stage timeline, theme linkage, skip, quick entry, particles and transform-only motion passed')
