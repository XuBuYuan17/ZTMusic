import assert from 'node:assert/strict'
import { pathToFileURL } from 'node:url'

const { chromium } = await import(pathToFileURL(process.env.PR9_PLAYWRIGHT_MODULE).href)
const browser = await chromium.launch({ headless: true })
const base = process.env.ZT_BROWSER_BASE || 'http://127.0.0.1:5184'
try {
  for (const desktop of [true, false]) {
    const page = await browser.newPage({ viewport: desktop ? { width: 1280, height: 800 } : { width: 390, height: 844 }, hasTouch: !desktop })
    const errors = []
    page.on('pageerror', error => errors.push(error.message))
    await page.addInitScript(() => localStorage.setItem('player_background', 'orb'))
    await page.goto(base + '/scripts/browser/mobile-render.html' + (desktop ? '?pcSurface=1' : ''))
    await page.waitForFunction(() => window.mobileFixture)
    await page.evaluate(isDesktop => isDesktop ? window.mobileFixture.pcMorph.open() : window.mobileFixture.openPlayer(), desktop)
    await page.waitForFunction(isDesktop => (isDesktop ? window.mobileFixture.pcMorph : window.mobileFixture.surface).phase === 'open', desktop)
    const player = page.locator(desktop ? '.player-morph' : '.ly-fullscreen')
    const bg = player.locator('.ambient-background')
    await bg.waitFor()
    assert.equal(await bg.getAttribute('data-ambient-preset'), 'aurora')
    assert.equal(await bg.locator('.ambient-layer').count(), 2)
    assert.equal(await bg.locator('.ambient-layer.active .ambient-field').count(), 3)
    assert.equal(await bg.locator('canvas').count(), 0, 'ambient background uses pure CSS layers without canvas')
    await page.evaluate(() => window.mobileFixture.setPlayerBackgroundMotion('full'))
    await page.waitForFunction(() => !document.querySelector('.ambient-background')?.classList.contains('paused'))
    const field = bg.locator('.ambient-layer.active .field-b')
    const transform = await field.evaluate(node => getComputedStyle(node).transform)
    await page.waitForTimeout(1600)
    assert.notEqual(await field.evaluate(node => getComputedStyle(node).transform), transform)
    await page.evaluate(() => window.mobileFixture.setPlayerBackgroundMotion('off'))
    await page.waitForFunction(() => document.querySelector('.ambient-background')?.classList.contains('paused'))
    const artwork = player.locator(desktop ? '.ly-cover' : '.am-flying-cover').first()
    assert.equal(await artwork.evaluate(node => getComputedStyle(node).boxShadow), 'none')
    await page.evaluate(() => window.mobileFixture.setPlayerTheme('vinyl'))
    await page.waitForFunction(() => document.querySelector('.ly-cover-wrap.vinyl-theme, .apple-music-player.vinyl-theme'))
    const sheenOpacity = await bg.locator('.ambient-layer.active .ambient-sheen').evaluate(node => Number(getComputedStyle(node).opacity))
    assert.ok(sheenOpacity > 0, 'vinyl theme reveals the conic sheen layer')
    if (!desktop) {
      await page.evaluate(() => document.documentElement.setAttribute('data-theme', 'light'))
      const lightBg = await bg.evaluate(node => getComputedStyle(node).backgroundColor)
      assert.equal(lightBg, 'rgba(0, 0, 0, 0)', 'mobile light theme keeps ambient background transparent over var(--bg)')
      await player.locator('.am-more-btn').click()
      const menu = player.locator('.am-more-menu')
      await menu.waitFor()
      const bounds = await menu.boundingBox()
      assert.ok(bounds && bounds.width > 300 && bounds.x >= 0, 'the more menu remains positioned against the viewport')
      await page.evaluate(() => document.querySelector('.am-more-btn').click())
      await menu.waitFor({ state: 'hidden' })
      await page.evaluate(() => window.mobileFixture.closePlayer())
      await page.waitForFunction(() => window.mobileFixture.surface.phase === 'closed')
      await page.evaluate(() => {
        document.documentElement.classList.add('mobile-floating-dock')
        document.querySelector('.player-bar-wrap').classList.add('floating-dock')
        window.mobileFixture.surface.beginDrag(700)
        window.mobileFixture.surface.dragTo(660)
      })
      await page.locator('.player-surface-mini').waitFor()
      for (const selector of ['.mini-player-open', '.mini-player-info', '.mini-player-play', '.mini-player-queue']) {
        const real = await page.locator(`.player-bar-wrap .mobile-mini-player ${selector}`).boundingBox()
        const clone = await page.locator(`.player-surface-mini ${selector}`).boundingBox()
        assert.ok(real && clone && Math.abs(real.y - clone.y) < 1.5 && Math.abs(real.height - clone.height) < 1.5, `${selector} remains aligned during the floating handoff`)
      }
    }
    assert.deepEqual(errors, [])
    await page.close()
  }
  console.log('player background: pure-CSS ambient layers, light-theme anti-flicker and floating dock handoff passed')
} finally {
  await browser.close()
}
