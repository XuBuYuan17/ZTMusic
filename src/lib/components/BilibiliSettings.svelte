<script lang="ts">
  import { onMount, onDestroy } from 'svelte'
  import { invoke } from '@tauri-apps/api/core'
  import QRCode from 'qrcode'
  import { isTauriRuntime } from '../utils/runtime.ts'
  import { guestPlayerUrl } from '../player/bilibili-guest.ts'

  type Status = { status: string; name: string | null }
  let account = $state('')
  let qr = $state('')
  let message = $state('')
  let busy = $state(false)
  let guestInput = $state('')
  let guestUrl = $state('')
  let guestError = $state('')
  let folders = $state<{ id: number; title: string; count: number }[]>([])
  let favoriteItems = $state<{ bvid: string; title: string; uploader: string; duration: number }[]>([])
  let favoriteFolder = $state<number | null>(null)
  let favoritePage = $state(1)
  let favoriteMore = $state(false)
  let favoriteBusy = $state(false)
  let favoriteError = $state('')
  let generation: number | null = null
  let requestId = 0
  let favoriteId = 0
  let timer: ReturnType<typeof setTimeout> | undefined
  let alive = true
  const available = isTauriRuntime()

  async function cancel(): Promise<void> {
    requestId++
    clearTimeout(timer)
    qr = ''
    const current = generation
    generation = null
    if (current !== null) await invoke('bili_qr_cancel', { generation: current })
  }

  async function poll(id: number, current: number): Promise<void> {
    try {
      const result = await invoke<Status>('bili_qr_poll', { generation: current })
      if (!alive || id !== requestId) return
      if (result.status === 'success') {
        account = result.name || ''
        qr = ''
        generation = null
        busy = false
        message = '登录成功'
      } else if (result.status === 'expired') {
        qr = ''
        busy = false
        message = '二维码已过期，请重新获取'
      } else {
        message = result.status === 'scanned' ? '已扫码，请在 B 站确认' : '请使用 B 站 App 扫码'
        timer = setTimeout(() => void poll(id, current), 2000)
      }
    } catch (error) {
      if (!alive || id !== requestId) return
      busy = false
      qr = ''
      message = error instanceof Error ? error.message : String(error)
    }
  }

  async function start(): Promise<void> {
    await cancel()
    favoriteId++
    favoriteBusy = false
    folders = []
    favoriteItems = []
    const id = ++requestId
    busy = true
    message = '正在获取二维码…'
    try {
      const result = await invoke<{ url: string; generation: number }>('bili_qr_start')
      if (!alive || id !== requestId) { await invoke('bili_qr_cancel', { generation: result.generation }); return }
      generation = result.generation
      qr = await QRCode.toDataURL(result.url, { width: 220, margin: 2 })
      if (!alive || id !== requestId) return
      message = '请使用 B 站 App 扫码'
      await poll(id, result.generation)
    } catch (error) {
      if (!alive || id !== requestId) return
      busy = false
      message = error instanceof Error ? error.message : String(error)
    }
  }

  async function logout(): Promise<void> {
    favoriteId++
    favoriteBusy = false
    await cancel()
    await invoke('bili_logout')
    account = ''
    folders = []
    favoriteItems = []
    message = '已退出 B 站账号'
    busy = false
  }

  function openGuest(): void {
    try { guestUrl = guestPlayerUrl(guestInput); guestError = '' }
    catch (error) { guestUrl = ''; guestError = error instanceof Error ? error.message : String(error) }
  }

  async function loadFolders(): Promise<void> {
    const id = ++favoriteId
    favoriteBusy = true
    favoriteError = ''
    try {
      const data = await invoke<typeof folders>('bili_favorites')
      if (alive && id === favoriteId) { folders = data; favoriteFolder = null; favoriteItems = [] }
    } catch (error) { if (alive && id === favoriteId) favoriteError = error instanceof Error ? error.message : String(error) }
    finally { if (id === favoriteId) favoriteBusy = false }
  }

  async function loadFavorite(folder: number, page = 1): Promise<void> {
    const id = ++favoriteId
    favoriteBusy = true
    favoriteError = ''
    try {
      const data = await invoke<{ items: typeof favoriteItems; hasMore: boolean }>('bili_favorite_items', { folder, page })
      if (alive && id === favoriteId) { favoriteFolder = folder; favoritePage = page; favoriteItems = data.items; favoriteMore = data.hasMore }
    } catch (error) { if (alive && id === favoriteId) favoriteError = error instanceof Error ? error.message : String(error) }
    finally { if (id === favoriteId) favoriteBusy = false }
  }

  onMount(() => {
    if (available) void invoke<Status>('bili_session').then(result => { if (alive) account = result.name || '' }).catch(() => { if (alive) message = '无法读取 B 站账号状态' })
  })
  onDestroy(() => { alive = false; void cancel().catch(() => {}) })
</script>

<section class="bili-settings" aria-labelledby="bili-heading">
  <h3 id="bili-heading">B 站账号 · 实验性</h3>
  {#if !available}
    <p>网页游客模式：输入公开视频的 BV 号或链接，使用 B 站官方播放器观看。账号登录和收藏夹请使用客户端。</p>
    <form onsubmit={(event) => { event.preventDefault(); openGuest() }}>
      <label for="bili-guest">B 站视频</label>
      <input id="bili-guest" bind:value={guestInput} placeholder="BV 号或 B 站视频链接" />
      <button type="submit" disabled={!guestInput.trim()}>打开</button>
    </form>
    {#if guestError}<p role="alert">{guestError}</p>{/if}
    {#if guestUrl}<iframe title="B 站游客播放器" src={guestUrl} allow="fullscreen; picture-in-picture" allowfullscreen referrerpolicy="no-referrer"></iframe><p>官方播放器独立播放，暂未接入哲听播放队列。</p>{/if}
  {:else}
    <p>{account ? `已登录：${account}` : '未登录'}。B 站与网易云账号分别管理。</p>
    <p>当前登录仅在应用运行期间保存，关闭应用后需要重新登录。</p>
    {#if qr}<img src={qr} alt="B 站登录二维码" width="220" height="220" />{/if}
    {#if message}<p role="status">{message}</p>{/if}
    {#if busy}<button type="button" onclick={() => { void cancel().then(() => { busy = false; message = '已取消登录' }) }}>取消</button>
    {:else}<button type="button" onclick={() => void start()}>{account ? '切换 B 站账号' : '扫码登录'}</button>{/if}
    {#if account}<button type="button" onclick={() => void logout()}>退出 B 站账号</button>{/if}
    {#if account}
      <button type="button" disabled={favoriteBusy} onclick={() => void loadFolders()}>查看 B 站收藏夹</button>
      {#if favoriteError}<p role="alert">{favoriteError}</p>{/if}
      {#if folders.length}
        <div class="bili-folders">{#each folders as folder}<button type="button" disabled={favoriteBusy} onclick={() => void loadFavorite(folder.id)}>{folder.title} · {folder.count} 项</button>{/each}</div>
      {/if}
      {#if favoriteFolder !== null}
        <p>收藏夹第 {favoritePage} 页；音源播放尚未接入。</p>
        <ul>{#each favoriteItems as item}<li>{item.title} · {item.uploader}</li>{/each}</ul>
        <div class="bili-folders"><button type="button" disabled={favoriteBusy || favoritePage <= 1} onclick={() => void loadFavorite(favoriteFolder!, favoritePage - 1)}>上一页</button><button type="button" disabled={favoriteBusy || !favoriteMore} onclick={() => void loadFavorite(favoriteFolder!, favoritePage + 1)}>下一页</button></div>
      {/if}
    {/if}
  {/if}
</section>

<style>
  .bili-settings { display: grid; gap: 10px; padding: 16px; }
  .bili-settings h3, .bili-settings p { margin: 0; }
  .bili-settings p { color: var(--text-secondary); font-size: 13px; }
  .bili-settings button { justify-self: start; padding: 8px 14px; border-radius: var(--radius-md); background: var(--bg-surface); color: var(--text); }
  .bili-settings img { border-radius: var(--radius-md); background: white; }
  .bili-settings form { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
  .bili-settings input { min-width: 0; padding: 8px; color: var(--text); background: var(--bg-surface); border: 1px solid var(--border); border-radius: var(--radius-md); }
  .bili-settings ul { margin: 0; padding-left: 20px; color: var(--text-secondary); font-size: 13px; }
  .bili-folders { display: flex; flex-wrap: wrap; gap: 8px; }
  .bili-settings iframe { width: 100%; aspect-ratio: 16 / 9; border: 0; border-radius: var(--radius-md); }
</style>
