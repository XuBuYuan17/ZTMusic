import assert from 'node:assert/strict'
import { pathToFileURL } from 'node:url'

const { chromium } = await import(pathToFileURL(process.env.PR9_PLAYWRIGHT_MODULE).href)
const browser = await chromium.launch({ headless: true })
const base = process.env.ZT_BROWSER_BASE || 'http://127.0.0.1:5184'
try {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })
  const errors = []
  page.on('pageerror', error => errors.push(error.message))
  await page.goto(base + '/scripts/browser/mobile-render.html')
  await page.waitForFunction(() => window.mobileFixture)
  const open = async () => {
    await page.evaluate(() => window.mobileFixture.navSurface.open())
    await page.waitForFunction(() => window.mobileFixture.navSurface.phase === 'open')
  }
  await open()
  const account = page.locator('.nav-account')
  assert.equal(await account.evaluate(node => getComputedStyle(node).touchAction), 'none')
  const box = await account.boundingBox()
  assert.ok(box)
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2)
  await page.mouse.down()
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2 + 220, { steps: 10 })
  await page.waitForFunction(() => window.mobileFixture.navSurface.phase === 'dragging')
  assert.equal(await page.locator('.nav-card__body').evaluate(node => node.inert), false, 'dragging preserves the active pointer target')
  await page.mouse.up()
  await page.waitForFunction(() => window.mobileFixture.navSurface.phase === 'closed')

  await open()
  await page.locator('.nav-entry[data-nav-view="settings"]').click()
  await page.waitForFunction(() => window.mobileFixture.navSurface.phase === 'closed')
  await page.waitForFunction(() => window.mobileFixture.snapshot().view === 'settings')

  await page.setViewportSize({ width: 360, height: 480 })
  await open()
  await page.waitForFunction(() => {
    const body = document.querySelector('.nav-card__body')
    return body && body.scrollHeight > body.clientHeight
  })
  assert.notEqual(await page.locator('.nav-entry').first().evaluate(node => getComputedStyle(node).touchAction), 'none', 'overflowing entries keep normal scrolling')
  assert.deepEqual(errors, [])
  console.log('mobile navigation: drag dismissal, click navigation and overflow scrolling passed')
} finally {
  await browser.close()
}
