import assert from 'node:assert/strict'
import { mkdir, writeFile } from 'node:fs/promises'
import { pathToFileURL } from 'node:url'
const { chromium } = await import(pathToFileURL(process.env.PR9_PLAYWRIGHT_MODULE).href)
const browser = await chromium.launch({ headless: true })
const base = process.env.ZT_BROWSER_BASE || 'http://127.0.0.1:5184'
const results = []
await mkdir('browser-artifacts', { recursive: true })
try {
  for (const deviceScaleFactor of [1, 1.25, 1.5]) {
    const page = await browser.newPage({ viewport: { width: 1280, height: 800 }, deviceScaleFactor })
    const errors = []
    page.on('pageerror', error => errors.push(error.message))
    await page.goto(base + '/scripts/browser/mobile-render.html?pcSurface=1')
    await page.waitForFunction(() => window.mobileFixture?.pcMorph && !document.documentElement.classList.contains('mobile-runtime'))
    await page.evaluate(() => window.mobileFixture.seekForSurfaceTest())
    const phase = value => page.waitForFunction(value => window.mobileFixture.pcMorph.phase === value, value)
    const sample = () => page.evaluate(async () => {
      const observations = []
      for (let i = 0; i < 8; i++) {
        await new Promise(resolve => requestAnimationFrame(resolve))
        const open = window.mobileFixture.pcMorph.phase === 'open'
        const node = document.querySelector(open ? '.player-morph .ly-cover-wrap' : '.player-morph .pm-flip-flyer')
        if (!node) continue
        const box = node.getBoundingClientRect()
        if (box.width > 0) observations.push({ width: box.width, height: box.height })
      }
      return observations
    })
    const assertSquare = (frames, label) => {
      assert.ok(frames.length, label + ': no visible cover geometry')
      for (const frame of frames) assert.ok(Math.abs(frame.width - frame.height) <= 1, label + ': ' + JSON.stringify(frame))
    }
    for (const theme of ['card', 'vinyl']) {
      await page.evaluate(theme => { window.mobileFixture.setPlayerTheme(theme); window.mobileFixture.pcMorph.open() }, theme)
      assertSquare(await sample(), theme + ' enter')
      await phase('open')
      for (const viewport of [{ width: 1600, height: 900 }, { width: 1024, height: 600 }, { width: 900, height: 560 }, { width: 800, height: 540 }, { width: 1280, height: 800 }]) {
        await page.setViewportSize(viewport)
        assertSquare(await sample(), theme + ' resize ' + JSON.stringify(viewport))
        const slider = page.locator('.player-morph [role=slider]').first()
        await page.evaluate(() => window.mobileFixture.setSurfaceTime(30))
        await slider.focus()
        await page.keyboard.press('ArrowRight')
        assert.equal(await slider.getAttribute('aria-valuenow'), '35')
        await page.keyboard.press('Home')
        assert.equal(await slider.getAttribute('aria-valuenow'), '0')
        await page.keyboard.press('End')
        assert.equal(await slider.getAttribute('aria-valuenow'), '180')
      }
      await page.evaluate(() => window.mobileFixture.setSurfaceTitle('很长的歌曲标题'.repeat(30)))
      assertSquare(await sample(), 'long title')
      await page.evaluate(() => window.mobileFixture.toggleSurfaceQueue())
      assertSquare(await sample(), 'queue open')
      await page.evaluate(() => window.mobileFixture.toggleSurfaceQueue())
      for (const cover of ['data:image/svg+xml,%3Csvg xmlns=%22http://www.w3.org/2000/svg%22 width=%22400%22 height=%22150%22%3E%3Crect width=%22400%22 height=%22150%22 fill=%22red%22/%3E%3C/svg%3E', '', '/__missing_pc_cover__.png', 'normal']) {
        await page.evaluate(value => window.mobileFixture.setSurfaceArtwork(value), cover)
        assertSquare(await sample(), 'artwork change')
      }
      await page.screenshot({ path: 'browser-artifacts/pc-surface-' + deviceScaleFactor + '-' + theme + '.png' })
      await page.evaluate(() => window.mobileFixture.pcMorph.close())
      assertSquare(await sample(), 'closing')
      await page.evaluate(() => window.mobileFixture.pcMorph.open())
      assertSquare(await sample(), 'reverse')
      await phase('open')
      await page.evaluate(() => window.mobileFixture.pcMorph.close())
      await phase('closed')
      results.push({ deviceScaleFactor, theme, status: 'passed' })
    }
    // Use the actual window chrome, not a synthetic header, in the desktop fixture.
    await page.evaluate(() => window.mobileFixture.setDesktopTitlebar(true))
    await page.waitForSelector('[data-window-chrome]')
    await page.evaluate(() => { window.originalChrome = document.querySelector('[data-window-chrome]') })
    const checkChrome = async () => {
      const layout = await page.evaluate(() => {
        const chrome = document.querySelector('[data-window-chrome]')
        const shell = document.querySelector('.app-shell').getBoundingClientRect()
        const rect = chrome.getBoundingClientRect()
        const close = chrome.querySelector('button[aria-label="关闭"]')
        const button = close.getBoundingClientRect()
        const hit = document.elementFromPoint(button.left + button.width / 2, button.top + button.height / 2)
        const panel = document.querySelector('.pm-container')
        return { height: rect.height, top: rect.top, bottom: rect.bottom, shellTop: shell.top, shellBottom: shell.bottom, viewport: innerHeight, same: chrome === window.originalChrome, hit: !!hit && close.contains(hit) && !close.closest('[inert]'), panelTop: panel?.getBoundingClientRect().top }
      })
      assert.equal(layout.top, 0)
      assert.equal(layout.height, 34)
      assert.ok(Math.abs(layout.shellTop - layout.bottom) <= 1)
      assert.ok(Math.abs(layout.shellBottom - layout.viewport) <= 1)
      assert.equal(layout.same, true, 'window chrome is never remounted by player state')
      assert.equal(layout.hit, true, 'window close button remains hit-testable')
      if (layout.panelTop !== undefined) assert.ok(layout.panelTop >= layout.bottom)
    }
    await checkChrome()
    await page.evaluate(() => window.mobileFixture.pcMorph.open())
    await phase('open')
    await checkChrome()
    assertSquare(await sample(), 'window chrome open')
    await page.screenshot({ path: 'browser-artifacts/pc-window-chrome-' + deviceScaleFactor + '.png' })
    await page.evaluate(() => window.mobileFixture.pcMorph.close())
    await phase('closed')
    await checkChrome()
    assert.deepEqual(errors, [], 'desktop runtime errors')
    await page.close()
  }
  console.log(JSON.stringify(results))
  await writeFile('browser-artifacts/pc-player-surface.json', JSON.stringify(results, null, 2))
} finally { await browser.close() }
