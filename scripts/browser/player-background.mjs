import assert from 'node:assert/strict'
import { mkdir } from 'node:fs/promises'
import { pathToFileURL } from 'node:url'
const { chromium }=await import(pathToFileURL(process.env.PR9_PLAYWRIGHT_MODULE).href)
const browser=await chromium.launch({headless:true})
const base=process.env.ZT_BROWSER_BASE || 'http://127.0.0.1:5184'
await mkdir('browser-artifacts',{recursive:true})
try {
  for(const desktop of [true,false]){
    const page=await browser.newPage({viewport:desktop?{width:1280,height:800}:{width:390,height:844},hasTouch:!desktop})
    const errors=[];page.on('pageerror',e=>errors.push(e.message))
    await page.goto(base+'/scripts/browser/mobile-render.html'+(desktop?'?pcSurface=1':''))
    await page.waitForFunction(()=>window.mobileFixture)
    await page.evaluate(desktop=>desktop?window.mobileFixture.pcMorph.open():window.mobileFixture.openPlayer(),desktop)
    await page.waitForFunction(desktop=>(desktop?window.mobileFixture.pcMorph:window.mobileFixture.surface).phase==='open',desktop)
    const bg=page.locator('.ambient-background')
    await bg.waitFor()
    await page.evaluate(()=>{window.testArtwork=document.querySelector('.ly-cover-wrap,.am-flying-cover');window.testLyrics=document.querySelector('.ly-lyrics-scroll,.am-lyrics-area')})
    for(const preset of ['aurora','cinema','paper','spotlight','atmosphere','orb','minimal']){
      await page.evaluate(preset=>window.mobileFixture.setPlayerBackground(preset),preset)
      await page.waitForFunction(preset=>document.querySelector('.ambient-layer.active')?.dataset.preset===preset,preset)
      await page.waitForTimeout(850)
      assert.equal(await bg.locator('.ambient-layer').count(),2)
      assert.equal(await page.evaluate(()=>window.testArtwork===document.querySelector('.ly-cover-wrap,.am-flying-cover') && window.testLyrics===document.querySelector('.ly-lyrics-scroll,.am-lyrics-area')),true)
      if(!desktop && preset==='paper'){await page.locator('.am-flying-cover').click();await page.waitForTimeout(650)}
      if(preset==='paper'){
        const color=await page.locator(desktop?'.ly-track-title':'.am-corner-title').evaluate(n=>getComputedStyle(n).color)
        assert.equal(color,'rgb(42, 41, 38)')
      }
      if(preset==='orb'){
        const canvas=bg.locator('.ambient-layer.active canvas')
        await canvas.waitFor()
        await page.waitForFunction(()=>Number(document.querySelector('.ambient-layer.active canvas')?.getAttribute('data-orb-frame'))>0)
        const size=await canvas.evaluate(n=>[n.width,n.height])
        assert.ok(Math.max(...size)<=192)
        await page.evaluate(()=>window.mobileFixture.setPlayerBackgroundMotion('off'))
        await page.waitForFunction(()=>document.querySelector('.ambient-layer.active canvas')?.getAttribute('data-orb-running')==='false')
        const frame=await canvas.getAttribute('data-orb-frame')
        await page.waitForTimeout(250)
        assert.equal(await canvas.getAttribute('data-orb-frame'),frame)
        await page.evaluate(()=>window.mobileFixture.setPlayerBackgroundMotion('slow'))
      }
      await page.screenshot({path:'browser-artifacts/ambient-'+(desktop?'pc':'mobile')+'-'+preset+'.png'})
      if(!desktop && preset==='paper'){await page.locator('.am-flying-cover').click();await page.waitForTimeout(650)}
    }
    await page.evaluate(()=>{window.mobileFixture.setPlayerBackground('aurora');window.mobileFixture.setPlayerBackgroundMotion('off')})
    assert.equal(await bg.getAttribute('data-ambient-motion'),'off')
    await page.evaluate(()=>window.mobileFixture.setPlayerBackgroundMotion('full'))
    await page.emulateMedia({reducedMotion:'reduce'})
    await page.waitForFunction(()=>document.querySelector('.ambient-background').classList.contains('paused'))
    await page.evaluate(()=>window.mobileFixture.setSurfaceArtwork('/__missing_ambient_cover__.png'))
    await page.waitForTimeout(200)
    assert.equal(await bg.locator('.ambient-layer').count(),2)
    await page.evaluate(()=>window.mobileFixture.setPlayerBackground('spotlight'))
    await page.reload()
    await page.waitForFunction(()=>window.mobileFixture)
    await page.evaluate(desktop=>desktop?window.mobileFixture.pcMorph.open():window.mobileFixture.openPlayer(),desktop)
    await page.waitForFunction(()=>document.querySelector('.ambient-background')?.dataset.ambientPreset==='spotlight')
    assert.deepEqual(errors,[])
    await page.close()
  }
  console.log('ambient background: seven presets, shared node identity, paper foreground, reduced motion and persisted selection passed')
}finally{await browser.close()}
