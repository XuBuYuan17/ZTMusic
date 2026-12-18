<script lang="ts">
  import { onMount, onDestroy } from 'svelte'
  import { biliCall as invoke, biliPreviewAvailable } from '../player/bilibili-transport.ts'
  import QRCode from 'qrcode'
  import { guestPlayerUrl } from '../player/bilibili-guest.ts'
  import { hiddenBiliFolders, setBiliFolderVisible } from '../player/bilibili-folders.ts'
  import { BILI_LIBRARY_CHANGE, biliCover, loadBiliFolders, notifyBiliLibraryChange, type BiliFolder } from '../player/bilibili-library.ts'
  import BiliFolderActions from './BiliFolderActions.svelte'
  import { router } from '../stores/router.svelte.ts'
  import { sourceStatus } from '../stores/source-status.svelte.ts'
  import Icon from './ui/Icon.svelte'
  import ToggleSwitch from './ui/ToggleSwitch.svelte'

  type Status = { status: string; name: string | null }
  let account = $state('')
  let qr = $state('')
  let message = $state('')
  let messageTone = $state<'info' | 'error'>('info')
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
        messageTone = 'info'
        folderId++
        folders = []
        foldersError = ''
        sourceStatus.setBiliConnected(true)
        notifyBiliLibraryChange()
      } else if (result.status === 'expired') {
        qr = ''
        busy = false
        message = '二维码已过期，请重新获取'
        messageTone = 'info'
      } else {
        message = result.status === 'scanned' ? '已扫码，请在 B 站确认' : '请使用 B 站 App 扫码'
        messageTone = 'info'
        timer = setTimeout(() => void poll(id, current), 2000)
      }
    } catch (error) {
      if (!alive || id !== requestId) return
      busy = false
      qr = ''
      message = error instanceof Error ? error.message : String(error)
      messageTone = 'error'
    }
  }

  async function start(): Promise<void> {
    try { await cancel() } catch {}
    folderId++
    foldersLoading = false
    if (!account) {
      folders = []
      foldersError = ''
    }
    const id = ++requestId
    busy = true
    message = '正在获取二维码…'
    messageTone = 'info'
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
      messageTone = 'error'
    }
  }

  async function cancelLogin(): Promise<void> {
    try { await cancel() } catch {}
    if (!alive) return
    busy = false
    message = '已取消登录'
    messageTone = 'info'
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
    messageTone = 'info'
    busy = false
    sourceStatus.setBiliConnected(false)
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
    if (!available) { sourceStatus.setBiliConnected(false); return }
    void invoke<Status>('bili_session').then(result => {
      if (!alive) return
      account = result.name || ''
      sourceStatus.setBiliConnected(result.status === 'success')
      if (result.status === 'success') void loadFolders()
    }).catch(() => {
      if (!alive) return
      message = '无法读取 B 站账号状态'
      messageTone = 'error'
      sourceStatus.setBiliConnected(false)
    })
    const refresh = () => { if (account) void loadFolders() }
    window.addEventListener(BILI_LIBRARY_CHANGE, refresh)
    return () => window.removeEventListener(BILI_LIBRARY_CHANGE, refresh)
  })
  onDestroy(() => { alive = false; void cancel().catch(() => {}) })
</script>

<section class="bili-settings" aria-label="B 站音源">
  {#if !available}
    <div class="bili-panel">
      <div class="bili-hero">
        <span class="bili-hero__icon" aria-hidden="true"><Icon name="bilibili" size={24} /></span>
        <div class="bili-hero__copy">
          <strong>B 站网页游客播放</strong>
          <small>输入公开视频的 BV 号或链接，使用 B 站官方播放器观看。账号登录与收藏夹请使用客户端。</small>
        </div>
      </div>
      <form class="bili-guest-form" onsubmit={(event) => { event.preventDefault(); openGuest() }}>
        <label for="bili-guest">B 站视频</label>
        <div class="bili-input-row">
          <input id="bili-guest" bind:value={guestInput} placeholder="BV 号或 B 站视频链接" />
          <button type="submit" class="bili-btn bili-btn--primary" disabled={!guestInput.trim()}>打开</button>
        </div>
      </form>
      {#if guestError}<p class="bili-status bili-status--error" role="alert">{guestError}</p>{/if}
      {#if guestUrl}
        <div class="bili-frame"><iframe title="B 站游客播放器" src={guestUrl} allow="fullscreen; picture-in-picture" allowfullscreen referrerpolicy="no-referrer"></iframe></div>
        <p class="bili-note">官方播放器独立播放，暂未接入哲听播放队列。</p>
      {/if}
    </div>
  {:else}
    {#if account}
      <div class="bili-account">
        <div class="bili-account__main">
          <span class="bili-avatar" aria-hidden="true">{account.slice(0, 1)}</span>
          <span class="bili-account__copy">
            <strong>{account}</strong>
            <small>已登录 B 站账号 · 收藏夹与多 P 音频已解锁</small>
          </span>
        </div>
        <div class="bili-account__actions">
          <button type="button" class="bili-btn bili-btn--ghost" disabled={busy} onclick={() => void start()}>切换账号</button>
          <button type="button" class="bili-btn bili-btn--ghost bili-btn--danger" onclick={() => void logout()}>退出登录</button>
        </div>
      </div>
    {/if}

    {#if qr}
      <div class="bili-qr">
        <div class="bili-qr__frame"><img src={qr} alt="B 站登录二维码" width="176" height="176" /></div>
        <div class="bili-qr__copy">
          <strong>使用 B 站 App 扫码</strong>
          <small>打开 B 站 App，点击扫一扫并确认登录。</small>
          {#if message}<p class="bili-status" class:error={messageTone === 'error'} role="status">{message}</p>{/if}
          <div class="bili-actions">
            <button type="button" class="bili-btn bili-btn--ghost" onclick={() => void cancelLogin()}>取消登录</button>
          </div>
        </div>
      </div>
    {:else if busy}
      <div class="bili-loading" role="status">
        <span class="bili-spinner" aria-hidden="true"></span>
        <span class="bili-loading__copy"><strong>正在获取登录二维码…</strong><small>请稍候</small></span>
        <button type="button" class="bili-btn bili-btn--ghost" onclick={() => void cancelLogin()}>取消</button>
      </div>
    {:else if !account}
      <div class="bili-welcome">
        <span class="bili-welcome__icon" aria-hidden="true"><Icon name="bilibili" size={28} /></span>
        <strong>登录 B 站账号</strong>
        <small>扫码后同步收藏夹与多 P 音频，登录凭据仅保存在本机。</small>
        {#if message}<p class="bili-status" class:error={messageTone === 'error'} role={messageTone === 'error' ? 'alert' : 'status'}>{message}</p>{/if}
        <button type="button" class="bili-btn bili-btn--primary" onclick={() => void start()}><Icon name="bilibili" size={16} />扫码登录</button>
      </div>
    {/if}

    {#if account && message && !busy && !qr}
      <p class="bili-status bili-status--account" class:error={messageTone === 'error'} role={messageTone === 'error' ? 'alert' : 'status'}>{message}</p>
    {/if}

    {#if account}
      <section class="bili-folders" aria-label="收藏夹管理">
        <header class="bili-folders__head">
          <div class="bili-copy">
            <strong>收藏夹管理</strong>
            <small>B 站账号中的收藏夹 · 隐藏开关仅影响本机</small>
          </div>
          {#if folders.length}
            <div class="bili-folders__meta">
              <span class="bili-count">{shownCount}/{folders.length}</span>
              <button type="button" class="bili-link" onclick={() => setAllFoldersVisible(shownCount < folders.length)}>{shownCount < folders.length ? '全部显示' : '全部隐藏'}</button>
            </div>
          {/if}
        </header>
        <div class="bili-actions">
          <button type="button" class="bili-btn bili-btn--primary" onclick={() => creatingFolder = true}><Icon name="add" size={16} />新建收藏夹</button>
          <button type="button" class="bili-btn bili-btn--ghost" disabled={foldersLoading} onclick={() => void loadFolders()}><Icon name="refresh" size={15} />刷新</button>
        </div>
        {#if foldersError}
          <p class="bili-status bili-status--error" role="alert">{foldersError}<button type="button" class="bili-inline-action" onclick={() => void loadFolders()}>重试</button></p>
        {:else if foldersLoading && !folders.length}
          <p class="bili-note" role="status">正在读取收藏夹…</p>
        {:else if !folders.length}
          <p class="bili-note">还没有收藏夹。</p>
        {:else}
          <ul class="bili-folder-list">
            {#each listedFolders as folder (folder.id)}
              {@const visible = !hiddenFolders.includes(folder.id)}
              <li class="bili-folder-row">
                <span class="bili-folder-cover">
                  {#if biliCover(folder.cover)}<img src={biliCover(folder.cover)} alt="" referrerpolicy="no-referrer" loading="lazy" />{:else}<Icon name="music" size={16} />{/if}
                </span>
                <button class="bili-folder-open" type="button" onclick={() => void router.goBiliFolder(folder)}>
                  <strong>{folder.title}</strong>
                  <small>{folder.count} 项 · {visible ? '资料库可见' : '本机隐藏'}</small>
                </button>
                <button class="bili-folder-more" type="button" aria-label={`管理收藏夹 ${folder.title}`} onclick={() => managingFolder = folder}><Icon name="more" size={19} /></button>
                <ToggleSwitch label={`在资料库显示 ${folder.title}`} checked={visible} onToggle={() => toggleFolder(folder.id, !visible)} />
              </li>
            {/each}
          </ul>
          {#if folders.length > FOLDER_PREVIEW}
            <button type="button" class="bili-more" aria-expanded={expanded} onclick={() => expanded = !expanded}>
              <span>{expanded ? '收起收藏夹' : `展开全部 ${folders.length} 个收藏夹`}</span>
              <span class="bili-more__icon" class:open={expanded}><Icon name="chevron-down" size={14} fill="none" /></span>
            </button>
          {/if}
        {/if}
      </section>
    {/if}
  {/if}
</section>
{#if creatingFolder || managingFolder}
  <BiliFolderActions folder={managingFolder} onClose={() => { creatingFolder = false; managingFolder = null }} />
{/if}

<style>
  .bili-settings { display: grid; color: var(--text); }
  .bili-panel { display: grid; gap: 14px; padding: 18px 16px; }
  .bili-hero, .bili-account { display: flex; align-items: center; gap: 12px; padding: 16px; }
  .bili-account { justify-content: space-between; flex-wrap: wrap; }
  .bili-account__main { display: flex; align-items: center; gap: 12px; flex: 1; min-width: 0; }
  .bili-account__copy, .bili-copy, .bili-hero__copy { display: grid; gap: 3px; min-width: 0; }
  .bili-account__copy strong, .bili-copy strong, .bili-hero__copy strong { overflow: hidden; font-size: 14px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .bili-account__copy small, .bili-copy small, .bili-hero__copy small, .bili-note, .bili-welcome small, .bili-qr__copy small { color: var(--text-secondary); font-size: 12px; line-height: 1.5; }
  .bili-avatar, .bili-hero__icon, .bili-welcome__icon { display: grid; place-items: center; flex: none; border-radius: 50%; background: var(--accent-bg); color: var(--accent); }
  .bili-avatar { width: 42px; height: 42px; font-size: 17px; font-weight: 700; }
  .bili-hero__icon, .bili-welcome__icon { width: 52px; height: 52px; }
  .bili-account__actions, .bili-actions { display: flex; flex-wrap: wrap; gap: 8px; }
  .bili-btn {
    display: inline-flex; align-items: center; justify-content: center; gap: 6px;
    min-height: 36px; padding: 0 14px;
    border: 1px solid transparent; border-radius: 999px;
    font: inherit; font-size: 12px; font-weight: 500; cursor: pointer;
    transition: background-color 140ms ease, border-color 140ms ease, color 140ms ease, scale 140ms ease;
  }
  .bili-btn:active { scale: 0.97; }
  .bili-btn:disabled { opacity: 0.5; cursor: default; }
  .bili-btn--primary { background: var(--accent); color: #fff; }
  .bili-btn--primary:hover:not(:disabled) { background: var(--accent-hover); }
  .bili-btn--ghost { border-color: var(--border); background: transparent; color: var(--text-secondary); }
  .bili-btn--ghost:hover:not(:disabled) { background: var(--bg-hover); color: var(--text); }
  .bili-btn--danger { color: var(--danger); }
  .bili-welcome { display: grid; justify-items: center; gap: 8px; padding: 26px 18px 24px; text-align: center; }
  .bili-welcome > strong { font-size: 16px; font-weight: 700; }
  .bili-welcome > small { max-width: 420px; }
  .bili-welcome .bili-btn { margin-top: 6px; min-height: 40px; padding: 0 18px; font-size: 13px; }
  .bili-status { margin: 0; color: var(--text-secondary); font-size: 12px; line-height: 1.5; }
  .bili-status.error { color: var(--danger); }
  .bili-status--account { padding: 0 16px 12px; }
  .bili-inline-action { margin-left: 8px; padding: 2px 8px; border: 1px solid currentColor; border-radius: 999px; background: transparent; color: inherit; font: inherit; font-size: 11px; cursor: pointer; }
  .bili-qr { display: flex; align-items: center; gap: 24px; padding: 22px 18px; }
  .bili-qr__frame { flex: none; display: grid; place-items: center; padding: 10px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: #fff; box-shadow: var(--shadow-sm); }
  .bili-qr__frame img { display: block; width: 176px; height: 176px; }
  .bili-qr__copy { display: grid; gap: 6px; min-width: 0; }
  .bili-qr__copy strong { font-size: 16px; font-weight: 700; }
  .bili-qr__copy .bili-actions { margin-top: 6px; }
  .bili-loading { display: flex; align-items: center; gap: 12px; padding: 24px 18px; }
  .bili-loading__copy { flex: 1; min-width: 0; display: grid; gap: 2px; }
  .bili-loading__copy strong { font-size: 14px; font-weight: 500; }
  .bili-loading__copy small { color: var(--text-secondary); font-size: 12px; }
  .bili-spinner { flex: none; width: 22px; height: 22px; border: 2px solid color-mix(in srgb, var(--accent) 24%, transparent); border-top-color: var(--accent); border-radius: 50%; animation: biliSpin 0.8s linear infinite; }
  @keyframes biliSpin { to { transform: rotate(360deg); } }
  .bili-folders { display: grid; gap: 10px; padding: 16px; border-top: 1px solid var(--border); }
  .bili-folders__head { display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; flex-wrap: wrap; }
  .bili-folders__meta { display: flex; align-items: center; gap: 8px; }
  .bili-count { color: var(--text-secondary); font-size: 12px; font-variant-numeric: tabular-nums; }
  .bili-link { min-height: 26px; padding: 0 2px; border: 0; background: transparent; color: var(--accent); font: inherit; font-size: 12px; cursor: pointer; }
  .bili-link:hover { text-decoration: underline; }
  .bili-note { margin: 0; }
  .bili-folder-list { display: grid; gap: 2px; margin: 0; padding: 0; list-style: none; }
  .bili-folder-row { display: flex; align-items: center; gap: 10px; min-width: 0; padding: 7px 6px; border-radius: var(--radius-md); }
  .bili-folder-row:hover { background: var(--bg-hover); }
  .bili-folder-cover { display: grid; place-items: center; flex: none; width: 40px; height: 40px; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-layer); color: var(--text-tertiary); }
  .bili-folder-cover img { width: 100%; height: 100%; object-fit: cover; }
  .bili-folder-open { flex: 1; min-width: 0; display: grid; gap: 2px; padding: 0; border: 0; background: transparent; color: inherit; text-align: left; cursor: pointer; }
  .bili-folder-open strong { overflow: hidden; font-size: 13px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .bili-folder-open small { color: var(--text-secondary); font-size: 11px; }
  .bili-folder-more { display: grid; place-items: center; flex: none; width: 36px; height: 36px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text-secondary); cursor: pointer; }
  .bili-folder-more:hover { background: var(--bg-hover); color: var(--text); }
  .bili-more { display: flex; align-items: center; justify-content: center; gap: 5px; min-height: 36px; padding: 0 12px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text-secondary); font: inherit; font-size: 12px; cursor: pointer; }
  .bili-more:hover { background: var(--bg-hover); color: var(--text); }
  .bili-more__icon { display: grid; place-items: center; transition: transform 160ms ease; }
  .bili-more__icon.open { transform: rotate(180deg); }
  .bili-guest-form { display: grid; gap: 6px; }
  .bili-guest-form label { color: var(--text-secondary); font-size: 12px; }
  .bili-input-row { display: flex; gap: 8px; }
  .bili-input-row input { box-sizing: border-box; flex: 1; min-width: 0; min-height: 38px; padding: 8px 10px; border: 1px solid var(--border); border-radius: var(--radius-sm); background: var(--bg); color: var(--text); font: inherit; font-size: 13px; }
  .bili-frame { overflow: hidden; border-radius: var(--radius-md); }
  .bili-frame iframe { display: block; width: 100%; aspect-ratio: 16 / 9; border: 0; }
  :global(html.mobile-runtime) .bili-qr { flex-direction: column; text-align: center; }
  :global(html.mobile-runtime) .bili-qr__copy { justify-items: center; }
  :global(html.mobile-runtime) .bili-btn { min-height: 44px; }
  :global(html.mobile-runtime) .bili-welcome { padding: 24px 16px; }
  @media (prefers-reduced-motion: reduce) {
    .bili-btn { transition: none; }
    .bili-spinner { animation: none; }
    .bili-more__icon { transition: none; }
  }
</style>
