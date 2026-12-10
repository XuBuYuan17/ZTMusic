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
    await page.goto(base + '/scripts/browser/mobile-render.html' + (desktop ? '?pcSurface=1' : ''))
    await page.waitForFunction(() => window.mobileFixture)
    await page.evaluate(isDesktop => isDesktop ? window.mobileFixture.pcMorph.open() : window.mobileFixture.openPlayer(), desktop)
    await page.waitForFunction(isDesktop => (isDesktop ? window.mobileFixture.pcMorph : window.mobileFixture.surface).phase === 'open', desktop)
    const player = page.locator(desktop ? '.player-morph' : '.ly-fullscreen')
    assert.equal(await player.locator('.ambient-background').count(), 0, 'the player does not render an animated background')
    const artwork = player.locator(desktop ? '.ly-cover' : '.am-flying-cover').first()
    assert.equal(await artwork.evaluate(node => getComputedStyle(node).boxShadow), 'none')
    if (!desktop) {
      await page.evaluate(() => document.documentElement.setAttribute('data-theme', 'light'))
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
  console.log('player background: static surfaces and mobile menu positioning passed')
} finally {
  await browser.close()
}
