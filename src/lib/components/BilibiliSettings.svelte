<script lang="ts">
  import { onMount, onDestroy } from 'svelte'
  import { biliCall as invoke, biliPreviewAvailable } from '../player/bilibili-transport.ts'
  import QRCode from 'qrcode'
  import { isTauriRuntime } from '../utils/runtime.ts'
  import { guestPlayerUrl } from '../player/bilibili-guest.ts'
  import { hiddenBiliFolders, setBiliFolderVisible } from '../player/bilibili-folders.ts'
  import { BILI_LIBRARY_CHANGE, biliCover, loadBiliFolders, notifyBiliLibraryChange, type BiliFolder } from '../player/bilibili-library.ts'
  import BiliFolderActions from './BiliFolderActions.svelte'
  import { router } from '../stores/router.svelte.ts'
  import Icon from './ui/Icon.svelte'

  type Status = { status: string; name: string | null }
  let account = $state('')
  let qr = $state('')
  let message = $state('')
  let busy = $state(false)
  let guestInput = $state('')
  let guestUrl = $state('')
  let guestError = $state('')
  let folders = $state<BiliFolder[]>([])
  let foldersLoading = $state(false)
  let foldersError = $state('')
  let hiddenFolders = $state(hiddenBiliFolders())
  let expanded = $state(false)
  let managingFolder = $state<BiliFolder | null>(null)
  let creatingFolder = $state(false)
  const FOLDER_PREVIEW = 6
  let listedFolders = $derived(expanded ? folders : folders.slice(0, FOLDER_PREVIEW))
  let generation: number | null = null
  let requestId = 0
  let folderId = 0
  let timer: ReturnType<typeof setTimeout> | undefined
  let alive = true
  const available = biliPreviewAvailable()
  const shownCount = $derived(folders.filter(folder => !hiddenFolders.includes(folder.id)).length)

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
        notifyBiliLibraryChange()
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
    folderId++
    foldersLoading = false
    folders = []
    foldersError = ''
    const id = ++requestId
    busy = true
    message = '正在获取二维码…'
    try {
      const result = await invoke<{ url: string; generation: number }>('bili_qr_start')
      if (!alive || id !== requestId) { await invoke('bili_qr_cancel', { generation: result.generation }); return }
      generation = result.generation
      qr = await QRCode.toDataURL(result.url, { width: 200, margin: 2 })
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
    folderId++
    foldersLoading = false
    await cancel()
    await invoke('bili_logout')
    account = ''
    folders = []
    foldersError = ''
    message = '已退出 B 站账号'
    busy = false
    notifyBiliLibraryChange()
  }

  function openGuest(): void {
    try { guestUrl = guestPlayerUrl(guestInput); guestError = '' }
    catch (error) { guestUrl = ''; guestError = error instanceof Error ? error.message : String(error) }
  }

  async function loadFolders(): Promise<void> {
    const id = ++folderId
    foldersLoading = true
    foldersError = ''
    const result = await loadBiliFolders()
    if (!alive || id !== folderId) return
    foldersLoading = false
    if (result.status === 'ok') folders = result.value
    else if (result.status === 'error') foldersError = result.message
  }

  function toggleFolder(id: number, visible: boolean): void {
    setBiliFolderVisible(id, visible)
    hiddenFolders = hiddenBiliFolders()
  }

  function setAllFoldersVisible(visible: boolean): void {
    for (const folder of folders) setBiliFolderVisible(folder.id, visible)
    hiddenFolders = hiddenBiliFolders()
  }

  onMount(() => {
    if (!available) return
    void invoke<Status>('bili_session').then(result => {
      if (!alive) return
      account = result.name || ''
      if (result.status === 'success') void loadFolders()
    }).catch(() => { if (alive) message = '无法读取 B 站账号状态' })
    const refresh = () => { if (account) void loadFolders() }
    window.addEventListener(BILI_LIBRARY_CHANGE, refresh)
    return () => window.removeEventListener(BILI_LIBRARY_CHANGE, refresh)
  })
  onDestroy(() => { alive = false; void cancel().catch(() => {}) })
</script>

<section class="bili-settings" aria-labelledby="bili-heading">
  <header class="bili-settings__head">
    <span class="bili-settings__icon" aria-hidden="true"><Icon name="music" size={20} /></span>
    <span class="bili-settings__title"><strong id="bili-heading">B 站音源</strong><small>{available ? '账号与收藏夹，独立于网易云' : '仅支持网页游客播放公开视频'}</small></span>
    {#if available}<span class="bili-settings__pill" class:bili-settings__pill--on={!!account}>{account ? '已登录' : '未登录'}</span>{/if}
  </header>

  {#if !available}
    <div class="bili-settings__card">
      <p class="bili-settings__hint">网页游客模式：输入公开视频的 BV 号或链接，使用 B 站官方播放器观看。账号登录和收藏夹请使用客户端。</p>
      <form onsubmit={(event) => { event.preventDefault(); openGuest() }}>
        <label for="bili-guest">B 站视频</label>
        <div class="bili-settings__inline">
          <input id="bili-guest" bind:value={guestInput} placeholder="BV 号或 B 站视频链接" />
          <button type="submit" class="bili-settings__primary" disabled={!guestInput.trim()}>打开</button>
        </div>
      </form>
      {#if guestError}<p class="bili-settings__error" role="alert">{guestError}</p>{/if}
      {#if guestUrl}
        <iframe title="B 站游客播放器" src={guestUrl} allow="fullscreen; picture-in-picture" allowfullscreen referrerpolicy="no-referrer"></iframe>
        <p class="bili-settings__hint">官方播放器独立播放，暂未接入哲听播放队列。</p>
      {/if}
    </div>
  {:else}
    <div class="bili-settings__card">
      <div class="bili-settings__row">
        <span class="bili-settings__avatar" aria-hidden="true">{#if account}{account.slice(0, 1)}{:else}<Icon name="music" size={18} />{/if}</span>
        <span class="bili-settings__row-copy">
          <strong>{account || '尚未登录 B 站'}</strong>
          <small>{isTauriRuntime() ? '登录信息保存在本机应用数据目录' : '登录信息保存在本机 .local 目录，重启预览服务后仍有效'}</small>
        </span>
        {#if account}<button type="button" class="bili-settings__ghost" onclick={() => void logout()}>退出</button>{/if}
      </div>
      {#if qr}<img class="bili-settings__qr" src={qr} alt="B 站登录二维码" width="200" height="200" />{/if}
      {#if message}<p class="bili-settings__hint" role="status">{message}</p>{/if}
      <div class="bili-settings__actions">
        {#if busy}
          <button type="button" class="bili-settings__ghost" onclick={() => { void cancel().then(() => { busy = false; message = '已取消登录' }) }}>取消登录</button>
        {:else}
          <button type="button" class="bili-settings__primary" onclick={() => void start()}>{account ? '切换账号' : '扫码登录'}</button>
        {/if}
      </div>
    </div>

    {#if account}
      <div class="bili-settings__card">
        <div class="bili-settings__row">
          <span class="bili-settings__row-copy">
            <strong>收藏夹管理</strong>
            <small>B 站账号中的真实收藏夹 · 隐藏开关仅影响本机</small>
          </span>
          {#if folders.length}
            <span class="bili-settings__count">{shownCount}/{folders.length}</span>
            <button type="button" class="bili-settings__link" onclick={() => setAllFoldersVisible(shownCount < folders.length)}>{shownCount < folders.length ? '全部显示' : '全部隐藏'}</button>
          {/if}
        </div>
        <div class="bili-settings__actions">
          <button class="bili-settings__primary" type="button" onclick={() => creatingFolder = true}><Icon name="add" size={16} /> 新建收藏夹</button>
          <button class="bili-settings__ghost" type="button" disabled={foldersLoading} onclick={() => void loadFolders()}>刷新</button>
        </div>
        {#if foldersError}
          <p class="bili-settings__error" role="alert">{foldersError}<button type="button" onclick={() => void loadFolders()}>重试</button></p>
        {:else if foldersLoading && !folders.length}
          <p class="bili-settings__hint" role="status">正在读取收藏夹…</p>
        {:else if !folders.length}
          <p class="bili-settings__hint">还没有收藏夹。</p>
        {:else}
          <ul class="bili-settings__folders">
            {#each listedFolders as folder (folder.id)}
              {@const visible = !hiddenFolders.includes(folder.id)}
              <li>
                <span class="bili-settings__folder-cover">
                  {#if biliCover(folder.cover)}<img src={biliCover(folder.cover)} alt="" referrerpolicy="no-referrer" loading="lazy" />{:else}<Icon name="music" size={16} />{/if}
                </span>
                <button class="bili-settings__folder-open bili-settings__row-copy" type="button" onclick={() => void router.goBiliFolder(folder)}><strong>{folder.title}</strong><small>{folder.count} 项 · {visible ? '资料库可见' : '本机隐藏'}</small></button>
                <button class="bili-settings__folder-more" type="button" aria-label={`管理收藏夹 ${folder.title}`} onclick={() => managingFolder = folder}><Icon name="more" size={19} /></button>
                <button type="button" class="bili-settings__switch" role="switch" aria-checked={visible} aria-label={`在资料库显示 ${folder.title}`} onclick={() => toggleFolder(folder.id, !visible)}><span></span></button>
              </li>
            {/each}
          </ul>
          {#if folders.length > FOLDER_PREVIEW}
            <button type="button" class="bili-settings__more" aria-expanded={expanded} onclick={() => expanded = !expanded}>
              <span>{expanded ? '收起收藏夹' : `展开全部 ${folders.length} 个收藏夹`}</span>
              <span class="bili-settings__more-icon" class:open={expanded}><Icon name="chevron-down" size={14} fill="none" /></span>
            </button>
          {/if}
        {/if}
      </div>
    {/if}
  {/if}
</section>
{#if creatingFolder || managingFolder}
  <BiliFolderActions folder={managingFolder} onClose={() => { creatingFolder = false; managingFolder = null }} />
{/if}

<style>
  .bili-settings { display: grid; gap: 12px; padding: 16px; color: var(--text); }
  .bili-settings__head { display: flex; align-items: center; gap: 10px; }
  .bili-settings__icon { display: grid; place-items: center; flex: none; width: 34px; height: 34px; border-radius: var(--radius-md); background: var(--accent-bg); color: var(--accent); }
  .bili-settings__title { display: grid; flex: 1; min-width: 0; gap: 2px; }
  .bili-settings__title strong { font-size: 14px; }
  .bili-settings__title small, .bili-settings__hint, .bili-settings__row-copy small { color: var(--text-secondary); font-size: 12px; line-height: 1.5; }
  .bili-settings__pill { flex: none; padding: 0 10px; border-radius: 999px; background: var(--bg-elevated); color: var(--text-secondary); font-size: 11px; line-height: 18px; }
  .bili-settings__pill--on { background: var(--accent-bg); color: var(--accent); }
  .bili-settings__card { display: grid; gap: 10px; padding: 14px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-elevated); }
  .bili-settings__row { display: flex; align-items: center; gap: 10px; }
  .bili-settings__row-copy { display: grid; flex: 1; min-width: 0; gap: 2px; }
  .bili-settings__row-copy strong { overflow: hidden; font-size: 13px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .bili-settings__avatar { display: grid; place-items: center; flex: none; width: 36px; height: 36px; border-radius: 50%; background: var(--accent-bg); color: var(--accent); font-size: 15px; font-weight: 500; }
  .bili-settings__count { flex: none; color: var(--text-secondary); font-size: 12px; font-variant-numeric: tabular-nums; }
  .bili-settings__hint { margin: 0; }
  .bili-settings__error { display: flex; align-items: center; gap: 8px; margin: 0; color: var(--danger); font-size: 12px; }
  .bili-settings__error button, .bili-settings__ghost { min-height: 32px; padding: 0 12px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text-secondary); font-size: 12px; }
  .bili-settings__primary { min-height: 34px; padding: 0 14px; border: 0; border-radius: 999px; background: var(--accent-bg); color: var(--accent); font-size: 13px; font-weight: 500; }
  .bili-settings__primary:disabled { opacity: .5; }
  .bili-settings__actions { display: flex; flex-wrap: wrap; gap: 8px; }
  .bili-settings__qr { justify-self: start; width: 200px; height: 200px; border-radius: var(--radius-md); background: #fff; }
  .bili-settings form, .bili-settings label { display: grid; gap: 6px; }
  .bili-settings label { color: var(--text-secondary); font-size: 12px; }
  .bili-settings__inline { display: flex; gap: 8px; }
  .bili-settings input { box-sizing: border-box; flex: 1; min-width: 0; min-height: 36px; padding: 8px 10px; border: 1px solid var(--border); border-radius: var(--radius-sm); background: var(--bg); color: var(--text); font: inherit; font-size: 13px; }
  .bili-settings iframe { width: 100%; aspect-ratio: 16 / 9; border: 0; border-radius: var(--radius-md); }
  .bili-settings__folders { display: grid; gap: 4px; margin: 0; padding: 0; list-style: none; }
  .bili-settings__link { flex: none; min-height: 26px; padding: 0 2px; border: 0; background: transparent; color: var(--text-secondary); font-size: 12px; cursor: pointer; }
  .bili-settings__link:hover { color: var(--text); }
  .bili-settings__more { display: flex; align-items: center; justify-content: center; gap: 4px; min-height: 34px; padding: 0 12px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text-secondary); font-size: 12px; cursor: pointer; }
  .bili-settings__more:hover { background: var(--bg-hover); color: var(--text); }
  .bili-settings__more-icon { display: grid; place-items: center; transition: transform 160ms ease; }
  .bili-settings__more-icon.open { transform: rotate(180deg); }
  .bili-settings__folders li { display: flex; align-items: center; gap: 10px; padding: 6px; border-radius: var(--radius-md); }
  .bili-settings__folders li:hover { background: var(--bg-hover); }
  .bili-settings__folder-cover { display: grid; place-items: center; flex: none; width: 38px; height: 38px; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-surface); color: var(--text-tertiary); }
  .bili-settings__folder-cover img { width: 100%; height: 100%; object-fit: cover; }
  .bili-settings__folder-open { text-align: left; padding: 0; border: 0; background: transparent; color: inherit; cursor: pointer; }
  .bili-settings__folder-more { display: grid; place-items: center; flex: none; width: 36px; height: 36px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text-secondary); cursor: pointer; }
  .bili-settings__folder-more:hover { background: var(--bg-hover); }
  .bili-settings__switch { position: relative; flex: none; width: 44px; height: 26px; padding: 0; border: 0; border-radius: 999px; background: var(--border); transition: background-color 160ms ease; }
  .bili-settings__switch span { position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%; background: #fff; transition: transform 160ms ease; }
  .bili-settings__switch[aria-checked="true"] { background: var(--accent); }
  .bili-settings__switch[aria-checked="true"] span { transform: translateX(18px); }
  @media (prefers-reduced-motion: reduce) {
    .bili-settings__switch, .bili-settings__switch span { transition: none; }
  }
</style>
