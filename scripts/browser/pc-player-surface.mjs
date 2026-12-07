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
        const node = document.querySelector(open ? '.player-morph .ly-cover-wrap' : '.player-morph .pm-fcover')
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
    assert.deepEqual(errors, [], 'desktop runtime errors')
    await page.close()
  }
  console.log(JSON.stringify(results))
  await writeFile('browser-artifacts/pc-player-surface.json', JSON.stringify(results, null, 2))
} finally { await browser.close() }
