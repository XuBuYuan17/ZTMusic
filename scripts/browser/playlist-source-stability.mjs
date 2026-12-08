import assert from 'node:assert/strict'
import { pathToFileURL } from 'node:url'

if (!process.env.PR9_PLAYWRIGHT_MODULE) throw new Error('Set PR9_PLAYWRIGHT_MODULE to an existing Playwright module')
const { chromium } = await import(pathToFileURL(process.env.PR9_PLAYWRIGHT_MODULE).href)
const browser = await chromium.launch({ headless: true, ...(process.env.ZT_BROWSER_CHANNEL ? { channel: process.env.ZT_BROWSER_CHANNEL } : {}) })
const base = process.env.ZT_BROWSER_URL || 'http://127.0.0.1:5173'
try {
  const context = await browser.newContext({ viewport: { width: 375, height: 667 }, isMobile: true, hasTouch: true })
  const page = await context.newPage()
  await page.route('**/*', route => {
    const url = new URL(route.request().url())
    if (url.origin === base && !url.pathname.startsWith('/ncm-api')) return route.continue()
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ code: 200, data: [], songs: [], ids: [] }) })
  })
  await page.goto(`${base}/scripts/browser/mobile-render.html`)
  await page.waitForFunction(() => Boolean(window.mobileFixture))
  await page.evaluate(() => { window.mobileFixture.login(); window.mobileFixture.navigate('library') })
  const source = page.locator('[data-route-key="library"]')
  const cabinet = source.locator('.library-playlists .cab')
  const card = cabinet.locator('.cab-open[data-card-id="9003"]')
  await card.waitFor()
  for (const mode of ['翻阅', '网格']) {
    await cabinet.getByRole('button', { name: mode, exact: true }).click()
    if (mode === '翻阅') {
      // The first click on a non-focused sleeve selects it; the next opens it.
      if (!(await card.locator('..').evaluate(node => node.classList.contains('focused')))) {
        await card.scrollIntoViewIfNeeded()
        await card.click()
      }
      await page.waitForFunction(() => document.querySelector('.cab-sleeve.focused .cab-open[data-card-id="9003"]'))
    }
    await card.scrollIntoViewIfNeeded()
    // Wait for the cabinet's own layout transition before measuring the route.
    await cabinet.evaluate(async node => {
      await Promise.all(node.getAnimations({ subtree: true }).filter(a => Number.isFinite(a.effect?.getComputedTiming().endTime)).map(a => a.finished.catch(() => {})))
    })
    const baseline = await source.boundingBox()
    assert.ok(baseline && baseline.width > 0)
    await card.click()
    await page.waitForFunction(() => document.querySelector('[data-route-key="library"].mobile-route-outgoing'))
    const during = await source.boundingBox()
    assert.ok(during && Math.abs(during.width - baseline.width) < 1, 'source width changed')
    assert.ok(Math.abs(during.x - baseline.x) < 1, 'source horizontal position changed')
    assert.ok(Math.abs(during.y - baseline.y) < 1, 'source vertical position changed')
    const computed = await source.evaluate(element => ({ position: getComputedStyle(element).position, transform: getComputedStyle(element).transform }))
    assert.equal(computed.position, 'fixed')
    assert.equal(computed.transform, 'none')
    await page.waitForFunction(() => !document.querySelector('[data-route-key="library"].mobile-route-outgoing'))
    // Capture the real outgoing animation before its completion, then inspect
    // paint order at a deterministic frame. Temporarily enable hit testing on
    // the inert sheet only for the probe; production interaction is unchanged.
    await page.evaluate(() => window.mobileFixture.back())
    await page.waitForFunction(() => document.querySelector('.playlist-sheet-page.mobile-route-outgoing')?.getAnimations().length)
    const paint = await page.evaluate(async () => {
      const sheet = document.querySelector('.playlist-sheet-page.mobile-route-outgoing')
      const route = document.querySelector('[data-route-key="library"]')
      const card = route.querySelector('.cab-open[data-card-id="9003"]')
      const animation = sheet.getAnimations()[0]
      animation.pause()
      animation.currentTime = Number(animation.effect.getComputedTiming().duration) * .25
      await new Promise(requestAnimationFrame)
      const oldPointer = sheet.style.getPropertyValue('pointer-events')
      const oldPriority = sheet.style.getPropertyPriority('pointer-events')
      const oldInert = sheet.inert
      try {
        sheet.inert = false
        sheet.style.setProperty('pointer-events', 'auto', 'important')
        const a = card.getBoundingClientRect(), b = sheet.getBoundingClientRect()
        const left = Math.max(a.left, b.left, 0), right = Math.min(a.right, b.right, innerWidth)
        const top = Math.max(a.top, b.top, 0), bottom = Math.min(a.bottom, b.bottom, innerHeight)
        const results = []
        if (right > left && bottom > top) {
          for (const x of [.25, .5, .75]) for (const y of [.25, .5, .75]) {
            const stack = document.elementsFromPoint(left + (right-left)*x, top + (bottom-top)*y)
            const sheetIndex = stack.findIndex(node => node === sheet || sheet.contains(node))
            const cardIndex = stack.findIndex(node => node === card || card.contains(node))
            if (sheetIndex !== -1 && cardIndex !== -1) results.push(sheetIndex < cardIndex)
          }
        }
        return { isolation: getComputedStyle(route).isolation, results }
      } finally {
        sheet.inert = oldInert
        if (oldPointer) sheet.style.setProperty('pointer-events', oldPointer, oldPriority)
        else sheet.style.removeProperty('pointer-events')
        animation.play()
      }
    })
    assert.equal(paint.isolation, 'isolate', mode + ': route must own a stacking context')
    assert.ok(paint.results.length > 0, mode + ': no overlapping card/sheet sample')
    assert.ok(paint.results.every(Boolean), mode + ': card painted above departing detail')
    await page.waitForFunction(() => !document.querySelector('.playlist-sheet-page.mobile-route-outgoing'))
    assert.equal(await source.evaluate(node => node.inert), false)
    assert.equal(await cabinet.getByRole('button', { name: mode, exact: true }).getAttribute('aria-pressed'), 'true')
  }
  console.log('playlist source: stable entry geometry and isolated card paint order on return')
} finally {
  await browser.close()
}
