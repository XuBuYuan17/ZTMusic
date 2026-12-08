import assert from 'node:assert/strict'
import { pathToFileURL } from 'node:url'
const { chromium } = await import(pathToFileURL(process.env.PR9_PLAYWRIGHT_MODULE).href)
const browser = await chromium.launch({ headless: true })
try {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })
  const writes = []
  let folders = [{ id: 100, title: '测试收藏夹', count: 0 }]
  await page.route('**/__bili_preview/**', async route => {
    const action = new URL(route.request().url()).pathname.split('/').at(-1)
    const body = route.request().postDataJSON()
    let json = {}
    switch (action) {
      case 'session': json = { status: 'success', name: 'B站测试账号' }; break
      case 'favorites': json = folders; break
      case 'fav-create':
        writes.push({ action, ...body })
        folders = [...folders, { id: 200, title: body.title, count: 0 }]
        break
      case 'fav-info': {
        const folder = folders.find(folder => folder.id === body.folder)
        json = { ...folder, intro: '原有简介', privacy: true, cover: '' }
        break
      }
      case 'fav-edit':
        writes.push({ action, ...body })
        folders = folders.map(folder => folder.id === body.folder ? { ...folder, title: body.title } : folder)
        break
      case 'fav-deal':
        writes.push({ action, ...body })
        folders = folders.map(folder => body.add.includes(folder.id) ? { ...folder, count: folder.count + 1 } : folder)
        break
      case 'fav-delete':
        writes.push({ action, ...body })
        folders = folders.filter(folder => folder.id !== body.folder)
        break
      default: return route.fulfill({ status: 400, json: { error: 'unexpected test action ' + action } })
    }
    await route.fulfill({ json })
  })
  await page.goto((process.env.ZT_BROWSER_BASE || 'http://127.0.0.1:5184') + '/scripts/browser/mobile-render.html')
  await page.waitForFunction(() => !!window.mobileFixture)
  await page.evaluate(() => { window.mobileFixture.logout(); window.mobileFixture.navigate('library') })
  await page.getByRole('button', { name: '打开收藏夹 测试收藏夹', exact: true }).waitFor()
  // The NetEase guest view must still render the real Bili library.
  await page.evaluate(() => window.mobileFixture.navigate('settings-sources'))
  const settings = page.locator('.bili-settings')
  await settings.getByRole('button', { name: '新建收藏夹', exact: true }).click()
  const create = page.getByRole('dialog', { name: '新建 B 站收藏夹', exact: true })
  await create.getByPlaceholder('收藏夹名称').fill('新收藏夹')
  await create.getByRole('button', { name: '创建', exact: true }).click()
  const manage = settings.getByRole('button', { name: '管理收藏夹 新收藏夹', exact: true })
  await manage.waitFor()
  await manage.click()
  const menu = page.getByRole('dialog', { name: 'B 站收藏夹管理', exact: true })
  await menu.getByRole('button', { name: '添加视频', exact: true }).click()
  const add = page.getByRole('dialog', { name: '添加视频到「新收藏夹」', exact: true })
  await add.getByPlaceholder('BV 号或 B 站视频链接').fill('BV1234567890')
  await add.getByRole('button', { name: '加入收藏夹', exact: true }).click()
  await add.waitFor({ state: 'detached' })
  await settings.getByRole('button', { name: /新收藏夹.*1 项/ }).waitFor()
  await manage.click()
  await menu.getByRole('button', { name: '编辑收藏夹', exact: true }).click()
  const editor = page.getByRole('dialog', { name: '编辑 B 站收藏夹', exact: true })
  await editor.getByLabel('收藏夹名称').fill('改名收藏夹')
  assert.equal(await editor.getByLabel('简介').inputValue(), '原有简介')
  assert.equal(await editor.getByLabel('私密收藏夹').isChecked(), true)
  await editor.getByRole('button', { name: '保存', exact: true }).click()
  const renamed = settings.getByRole('button', { name: '管理收藏夹 改名收藏夹', exact: true })
  await renamed.click()
  await menu.getByRole('button', { name: '删除收藏夹（同步 B 站）', exact: true }).click()
  const del = page.getByRole('dialog', { name: '删除 B 站收藏夹', exact: true })
  await del.getByRole('button', { name: '删除', exact: true }).click()
  await renamed.waitFor({ state: 'detached' })
  assert.deepEqual(writes, [
    { action: 'fav-create', title: '新收藏夹', privacy: false },
    { action: 'fav-deal', bvid: 'BV1234567890', add: [200], del: [] },
    { action: 'fav-edit', folder: 200, title: '改名收藏夹', intro: '原有简介', privacy: true },
    { action: 'fav-delete', folder: 200 },
  ])
  console.log('Bili collection UI: independent login, create, add, refresh, delete passed')
} finally { await browser.close() }
