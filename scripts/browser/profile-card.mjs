import assert from 'node:assert/strict'
import { pathToFileURL } from 'node:url'
if (!process.env.PR9_PLAYWRIGHT_MODULE) throw new Error('Set PR9_PLAYWRIGHT_MODULE to the existing Playwright module')
const { chromium } = await import(pathToFileURL(process.env.PR9_PLAYWRIGHT_MODULE).href)
const base = process.env.ZT_BROWSER_URL || 'http://127.0.0.1:5196'
const browser = await chromium.launch({headless:true})
try {
  const page = await browser.newPage({viewport:{width:390,height:844}})
  const errors = []
  page.on('pageerror', error => errors.push(error.message))
  await page.route('**/*', route => {
    const url = new URL(route.request().url())
    if (url.origin === base && !url.pathname.startsWith('/ncm-api')) return route.continue()
    return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify({code:200,data:[],songs:[],ids:[]})})
  })
  await page.goto(base + '/scripts/browser/mobile-render.html')
  await page.waitForFunction(() => Boolean(window.mobileFixture))
  await page.evaluate(async () => {
    const {cardBackdrop} = await import('/src/lib/stores/card-backdrop.svelte.ts')
    const {player} = await import('/src/lib/stores/player.svelte.ts')
    window.profileTest = {cardBackdrop,player}
    window.mobileFixture.login()
    window.mobileFixture.navigate('library')
    cardBackdrop.setMode('spectrum')
    player.playing = true
    player.loading = false
  })
  const card = page.locator('.mobile-route-page:not([inert]) .account-card')
  await card.waitFor()
  const slot = card.locator('.profile-visual')
  await page.waitForFunction(() => document.querySelector('.mobile-route-page:not([inert]) .profile-visual')?.getAttribute('data-moving') === 'true')
  for (const theme of ['light','dark']) {
    await page.evaluate(theme => document.documentElement.dataset.theme = theme,theme)
    for (const width of [320,360,390,480]) {
      await page.setViewportSize({width,height:844})
      const geometry = await card.evaluate(node => {
        const slot = node.querySelector('.account-card__visual')
        return {width:node.clientWidth,scroll:node.scrollWidth,position:getComputedStyle(slot).position,
          social:getComputedStyle(node.querySelector('.account-card__social')).display,
          stats:node.querySelectorAll('.account-card__stats dd').length,
          tiles:[...node.querySelectorAll('.account-card__stats > div')].map(el=>({border:getComputedStyle(el).borderTopWidth,background:getComputedStyle(el).backgroundColor})),
          signature:node.querySelector('.account-card__signature') ? getComputedStyle(node.querySelector('.account-card__signature')).gridColumn : null,
          buttons:[...node.querySelectorAll('button.connection-chip')].map(el=>el.getBoundingClientRect().height)}
      })
      assert.ok(geometry.scroll <= geometry.width + 2, 'no horizontal overflow at '+width)
      assert.equal(geometry.position,'absolute')
      assert.notEqual(geometry.social,'none')
      assert.equal(geometry.stats,3)
      assert.ok(geometry.tiles.every(tile=>tile.border==='0px' && tile.background==='rgba(0, 0, 0, 0)'), 'no nested stat surfaces at '+width)
      if (geometry.signature) assert.equal(geometry.signature,'1 / -1')
      assert.ok(geometry.buttons.every(height=>height>=44), 'connection actions retain touch targets')
    }
  }
  await page.emulateMedia({reducedMotion:'reduce'})
  await page.waitForFunction(() => document.querySelector('.mobile-route-page:not([inert]) .profile-visual')?.getAttribute('data-moving') === 'false')
  await page.emulateMedia({reducedMotion:'no-preference'})
  await page.evaluate(() => {window.profileTest.player.playing = false})
  await page.waitForFunction(() => document.querySelector('.mobile-route-page:not([inert]) .profile-visual')?.getAttribute('data-moving') === 'false')
  assert.equal(await slot.locator('.profile-spectrum span').first().evaluate(node => getComputedStyle(node).animationPlayState),'paused')
  await page.evaluate(() => {window.profileTest.player.playing = true; window.mobileFixture.navigate('explore')})
  await page.waitForFunction(() => document.querySelector('.profile-visual')?.getAttribute('data-moving') !== 'true')
  await page.setViewportSize({width:1600,height:900})
  await page.evaluate(() => {window.mobileFixture.setLayout('desktop');window.mobileFixture.navigate('library')})
  const wide = page.locator('.account-card:visible').first()
  await wide.waitFor()
  await page.waitForFunction(() => [...document.querySelectorAll('.account-card')].some(node => node.clientWidth >= 720))
  const dimensions = await wide.evaluate(node => {
    const layout = node.querySelector('.account-card__layout'), content = node.querySelector('.account-card__content'), visual = node.querySelector('.account-card__visual')
    return {total:layout.clientWidth,content:content.offsetWidth,visual:visual.offsetWidth,position:getComputedStyle(visual).position}
  })
  assert.equal(dimensions.position,'relative')
  assert.ok(Math.abs(dimensions.content / dimensions.total - .58) < .02)
  assert.ok(Math.abs(dimensions.visual / dimensions.total - .42) < .02)
  assert.deepEqual(errors,[])
  console.log('profile card browser: mobile geometry, playback lifecycle, reduced motion and desktop split passed')
} finally { await browser.close() }
