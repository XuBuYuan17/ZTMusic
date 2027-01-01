import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const ROOT = new URL('../../../', import.meta.url)

function luminance(hex) {
  const channels = hex.match(/[a-f\d]{2}/gi).map(value => Number.parseInt(value, 16) / 255)
  const linear = channels.map(value => value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4)
  return linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722
}

function contrast(foreground, background) {
  const light = Math.max(luminance(foreground), luminance(background))
  const dark = Math.min(luminance(foreground), luminance(background))
  return (light + 0.05) / (dark + 0.05)
}

const appCss = await readFile(new URL('src/app.css', ROOT), 'utf8')
const darkTheme = appCss.match(/\[data-theme="dark"\]\s*\{([\s\S]*?)\n\}/)?.[1] || ''
const darkSurface = darkTheme.match(/--bg-surface:\s*(#[a-f\d]{6})/i)?.[1]
const darkTertiary = darkTheme.match(/--text-tertiary:\s*(#[a-f\d]{6})/i)?.[1]

assert.ok(darkSurface && darkTertiary, '暗色主题必须声明表面色和三级文字色')
assert.ok(contrast(darkTertiary, darkSurface) >= 4.5, '暗色三级文字在表面色上至少达到 WCAG AA 对比度')

// 浅色主题同样要够看：面板在浅色下更亮，三级文字最容易被冲淡
const rootTheme = appCss.match(/:root \{([\s\S]*?)\n\}/)?.[1] || ''
const lightSurface = rootTheme.match(/--bg-surface:\s*(#[a-f\d]{6})/i)?.[1]
const lightTertiary = rootTheme.match(/--text-tertiary:\s*(#[a-f\d]{6})/i)?.[1]

assert.ok(lightSurface && lightTertiary, '浅色主题必须声明表面色和三级文字色')
assert.ok(contrast(lightTertiary, lightSurface) >= 4.5, '浅色三级文字在表面色上至少达到 WCAG AA 对比度')

const shellCss = await readFile(new URL('src/styles/shell.css', ROOT), 'utf8')
const radiusDeclaration = 'border-' + 'radius'
assert.match(shellCss, new RegExp(`\\.nav-item\\s*\\{[\\s\\S]*?${radiusDeclaration}:\\s*var\\(--radius-md\\)`))

const searchCss = await readFile(new URL('src/styles/search-overlay.css', ROOT), 'utf8')
assert.match(searchCss, new RegExp(`\\.so-tabs button\\s*\\{[\\s\\S]*?${radiusDeclaration}:\\s*var\\(--radius-sm\\)`))

const playerCss = await readFile(new URL('src/styles/player-bar.css', ROOT), 'utf8')
const genericAction = playerCss.indexOf('.action-btn {')
const desktopMobileNextGuard = playerCss.indexOf('.player-bar .action-btn--mobile-next { display: none; }')
assert.ok(desktopMobileNextGuard > genericAction, '桌面隐藏规则必须位于通用 action 按钮规则之后')

console.log('UI harmony self-check: contrast, radii and desktop player controls are consistent')

// More actions share one button implementation on both layout surfaces.
const moreButton = await readFile(new URL('src/lib/components/ui/MoreButton.svelte',ROOT),'utf8')
const songMore = await readFile(new URL('src/lib/components/SongMoreButton.svelte',ROOT),'utf8')
const playerMore = await readFile(new URL('src/lib/components/PlayerMoreMenu.svelte',ROOT),'utf8')
const pcPlayer = await readFile(new URL('src/lib/components/PCPlayer.svelte',ROOT),'utf8')
const sharedBack = await readFile(new URL('src/lib/components/ui/BackButton.svelte',ROOT),'utf8')
assert.ok(moreButton.includes('name="more"') && moreButton.includes('bind:this={element}'))
for(const consumer of [songMore,playerMore,pcPlayer]) assert.ok(consumer.includes('<MoreButton'), 'same more button on list and player')
assert.ok(!pcPlayer.includes('<BackButton') && sharedBack.includes('class="back-button"'), 'PC lyrics close lives on the top-center handle rather than a duplicate back pill')
const chromeVisibility = await readFile(new URL('src/lib/app/chrome-visibility.svelte.ts',ROOT),'utf8')
const lyricsDock = await readFile(new URL('src/lib/components/LyricsDock.svelte',ROOT),'utf8')
const lyricsVolume = await readFile(new URL('src/lib/components/LyricsVolumeControl.svelte',ROOT),'utf8')
assert.ok(pcPlayer.includes('createHoverReveal') && pcPlayer.includes('registerChromeZone'), 'PC lyrics volume pill reveals on approach')
assert.ok(pcPlayer.includes('chrome.visible') && !pcPlayer.includes('scheduleVolumeHide'), 'PC lyrics volume shares the one top-chrome hide clock instead of its own timer')
assert.ok(lyricsDock.includes('chrome.visible') && !lyricsDock.includes('scheduleHide'), 'lyrics dock shares the same top-chrome hide clock')
assert.ok(lyricsVolume.includes('chrome.visible'), 'the volume popup must close together with the rest of the top chrome')
assert.ok(chromeVisibility.includes('CHROME_HIDE_DELAY = 5000'), 'top chrome auto-hide delay is defined in exactly one place')
assert.ok(appCss.includes('--control-touch: 44px') && appCss.includes('--motion-press: 120ms'))
assert.ok(moreButton.includes('prefers-reduced-motion: no-preference') && moreButton.includes('.zt-more-glyph'))

const pageHeading = await readFile(new URL('src/lib/components/ui/PageHeading.svelte', ROOT), 'utf8')
const iconAction = await readFile(new URL('src/lib/components/ui/IconActionButton.svelte', ROOT), 'utf8')
const libraryHeading = await readFile(new URL('src/lib/pages/pc/Library.svelte', ROOT), 'utf8')
const mobileHeading = await readFile(new URL('apps/mobile/src/components/MobileApp.svelte', ROOT), 'utf8')
const mobileHeaderCss = await readFile(new URL('apps/mobile/src/styles/app-mobile.css', ROOT), 'utf8')
const mobilePageBar = await readFile(new URL('apps/mobile/src/components/MobilePageBar.svelte', ROOT), 'utf8')
assert.ok(libraryHeading.includes('<PageHeading') && mobileHeading.includes('<MobilePageBar') && mobilePageBar.includes('<PageHeading'))
assert.equal((libraryHeading.match(/<PageHeading /g) || []).length, 1)
assert.ok(pageHeading.includes('<h1') && pageHeading.includes('{@render actions()}'))
assert.ok(iconAction.includes("icon === 'more'") && iconAction.includes('<MoreButton'))
assert.ok(iconAction.includes('aria-pressed={pressed}') && iconAction.includes('{disabled}'))
assert.ok(!mobileHeaderCss.includes('button:last-child:not(.back-button) svg { rotate'))
assert.ok(mobilePageBar.includes('onclick={action.run}') && mobileHeading.includes('activeChrome?.back'))
