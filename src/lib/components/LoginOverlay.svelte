<script lang="ts">
  import { dialogFocus, desktopPanel, desktopFeedback } from '../app/desktop-motion.ts'
  import SheetHandle from './ui/SheetHandle.svelte'
  import QRCode from 'qrcode'
  import { tick } from 'svelte'
  import { auth } from '../stores/auth.svelte.ts'
  import { fade } from 'svelte/transition'
  import Spinner from './Spinner.svelte'
  import DevicePairing from './DevicePairing.svelte'
  import ZtAccountForm from './ZtAccountForm.svelte'
  import { biliCall, biliPreviewAvailable } from '../player/bilibili-transport.ts'
  import { BILI_FOLDERS_CHANGE } from '../player/bilibili-folders.ts'

  type LoginMode = 'qr' | 'phone' | 'email' | 'device' | 'zt' | 'bili'

  // B 站只在桌面端 / 本地预览可用；浏览器直连公网版没有这套 IPC
  const biliAvailable = biliPreviewAvailable()
  // 每个来源单独成组，各有各的颜色（网易云红 / 哲听蓝 / ZT 青 / B 站粉）
  const loginGroups = [
    { id: 'netease', label: '网易云', modes: [
      { id: 'qr' as const, label: '扫码登录' },
      { id: 'phone' as const, label: '手机号' },
      { id: 'email' as const, label: '邮箱' },
    ] },
    { id: 'zheting', label: '哲听', modes: [{ id: 'device' as const, label: '扫码登录' }] },
    { id: 'zt', label: 'ZT 账户', modes: [{ id: 'zt' as const, label: '邮箱登录' }] },
    { id: 'bili', label: 'B 站', modes: [{ id: 'bili' as const, label: '扫码登录' }] },
  ].filter(group => group.id !== 'bili' || biliAvailable)

  let { showLogin = false, onClose, onLoginSuccess }: { showLogin?: boolean; onClose?: () => void; onLoginSuccess?: () => void } = $props()

  let mode = $state<LoginMode>('qr')
  let phone = $state('')
  let email = $state('')
  let password = $state('')
  let qrImg = $state('')
  let qrUrl = $state('')
  let qrStatus = $state('')
  let processing = $state(false)
  let error = $state('')
  let qrCancel: (() => void) | undefined
  let pollActive = $state(false)
  let qrRequestId = 0
  let loginRequestId = 0
  let phoneInput = $state<HTMLInputElement | null>(null)
  let emailInput = $state<HTMLInputElement | null>(null)
  let tabPointer: number | null = null
  let suppressTabClickUntil = 0
  // ── B 站扫码 ──
  let biliQr = $state('')
  let biliStatus = $state('')
  let biliError = $state('')
  let biliName = $state('')
  let biliGeneration = $state<number | null>(null)
  let biliTimer: ReturnType<typeof setTimeout> | undefined
  let biliRequestId = 0

  $effect(() => {
    if (showLogin && mode === 'qr') startQr()
    else if (showLogin && mode === 'bili') void startBili()
    return () => {
      qrCancel?.(); pollActive = false; qrRequestId += 1
      void cancelBili()
    }
  })

  async function cancelBili(): Promise<void> {
    biliRequestId += 1; clearTimeout(biliTimer)
    const generation = biliGeneration; biliGeneration = null
    if (generation !== null) await biliCall('bili_qr_cancel', { generation }).catch(() => {})
  }

  /** B 站扫码：先看是否已有落盘的会话，没有才取新二维码并轮询 */
  async function startBili(): Promise<void> {
    const requestId = ++biliRequestId
    clearTimeout(biliTimer)
    biliQr = ''
    biliError = ''
    biliName = ''
    biliStatus = '正在获取 B 站二维码…'
    try {
      const existing = await biliCall<{ status: string; name: string | null }>('bili_session').catch(() => null)
      if (requestId !== biliRequestId || !showLogin) return
      if (existing?.status === 'success') {
        biliName = existing.name || 'B 站账号'
        biliStatus = ''
        return
      }
      const start = await biliCall<{ url: string; generation: number }>('bili_qr_start')
      if (requestId !== biliRequestId || !showLogin) return
      biliGeneration = start.generation
      biliQr = await QRCode.toDataURL(start.url, { width: 256, margin: 2, errorCorrectionLevel: 'M', color: { dark: '#000000', light: '#ffffff' } })
      if (requestId !== biliRequestId || !showLogin) return
      biliStatus = '请使用 B 站 App 扫码'
      scheduleBiliPoll(requestId, start.generation)
    } catch (e) {
      if (requestId !== biliRequestId) return
      biliStatus = ''
      biliError = (e as { message?: string } | null | undefined)?.message || '获取 B 站二维码失败'
    }
  }

  function scheduleBiliPoll(requestId: number, generation: number): void {
    const tick = async (): Promise<void> => {
      if (requestId !== biliRequestId || !showLogin) return
      try {
        const result = await biliCall<{ status: string; name: string | null }>('bili_qr_poll', { generation })
        if (requestId !== biliRequestId || !showLogin) return
        if (result.status === 'success') {
          biliGeneration = null
          biliQr = ''
          biliName = result.name || 'B 站账号'
          biliStatus = ''
          // 资料库据此重新拉一次收藏夹
          window.dispatchEvent(new CustomEvent(BILI_FOLDERS_CHANGE))
          return
        }
        if (result.status === 'scanned') biliStatus = '已扫码，请在手机上确认'
        else if (result.status === 'expired') {
          biliQr = ''
          biliGeneration = null
          biliStatus = 'B 站二维码已过期'
          return
        }
        biliTimer = setTimeout(() => void tick(), 1500)
      } catch (e) {
        if (requestId !== biliRequestId) return
        biliStatus = ''
        biliError = (e as { message?: string } | null | undefined)?.message || 'B 站登录失败'
      }
    }
    biliTimer = setTimeout(() => void tick(), 1200)
  }

  // 切换模式后自动 focus 到输入框
  $effect(() => {
    if (!showLogin) return
    if (mode === 'phone') tick().then(() => phoneInput?.focus())
    else if (mode === 'email') tick().then(() => emailInput?.focus())
  })

  async function startQr(): Promise<void> {
    const requestId = ++qrRequestId
    qrImg = ''
    qrStatus = '正在获取二维码…'
    error = ''
    pollActive = false
    qrCancel?.()
    qrCancel = undefined
    try {
      const { key, qrurl, qrimg } = await auth.getQrCode()
      if (requestId !== qrRequestId || mode !== 'qr' || !showLogin) return
      if (!qrurl && !qrimg) { error = '二维码生成失败，请切换手机号登录'; return }
      qrUrl = qrurl
      qrImg = qrurl
        ? await QRCode.toDataURL(qrurl, { width: 256, margin: 2, errorCorrectionLevel: 'M', color: { dark: '#000000', light: '#ffffff' } })
        : qrimg
      if (requestId !== qrRequestId || mode !== 'qr' || !showLogin) return
      qrStatus = '请使用网易云音乐APP扫码'
      pollActive = true

      const { promise, cancel } = auth.startQrPolling(key, (code: unknown) => {
        if (requestId !== qrRequestId) return
        if (code === 801) qrStatus = '请使用网易云音乐APP扫码'
        else if (code === 802) qrStatus = '已扫码，请在手机上确认'
        else if (code === 803) qrStatus = '授权登录成功，正在获取账号信息...'
        else if (code === 800) qrStatus = '二维码已过期，请点击重新获取'
      })
      qrCancel = cancel
      const cookie = await promise
      if (requestId !== qrRequestId) return
      pollActive = false
      await auth.qrLogin(cookie)
      if (requestId !== qrRequestId) return
      onLoginSuccess?.()
      onClose?.()
    } catch (e) {
      if (requestId !== qrRequestId) return
      pollActive = false
      error = (e as { message?: string } | null | undefined)?.message || '二维码登录失败'
      qrStatus = ''
    }
  }

  async function handleLogin() {
    if (processing) return
    processing = true
    error = ''
    const requestId = ++loginRequestId
    try {
      if (mode === 'phone') {
        if (!/^1[3-9]\d{9}$/.test(phone)) { error = '请输入有效的手机号'; processing = false; return }
        if (!password) { error = '请输入密码'; processing = false; return }
        await auth.login('phone', { phone, password })
      } else if (mode === 'email') {
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) { error = '请输入有效的邮箱'; processing = false; return }
        if (!password) { error = '请输入密码'; processing = false; return }
        await auth.login('email', { email, password })
      }
      if (requestId !== loginRequestId) return
      password = ''
      onLoginSuccess?.()
      onClose?.()
    } catch (e) {
      if (requestId !== loginRequestId) return
      error = (e as { message?: string } | null | undefined)?.message || '登录失败'
    }
    processing = false
  }

  function switchMode(m: LoginMode): void {
    mode = m
    error = ''
    qrStatus = ''
    qrCancel?.()
    qrRequestId += 1
    pollActive = false
    if (m !== 'bili') void cancelBili()
  }

  function holdTabFocus(e: PointerEvent): void {
    if (e.pointerType !== 'touch' || !e.isPrimary || !(document.activeElement instanceof HTMLInputElement)) return
    tabPointer = e.pointerId
    e.preventDefault()
  }

  function releaseTabFocus(e: PointerEvent, nextMode: LoginMode): void {
    if (e.pointerId !== tabPointer) return
    tabPointer = null
    const bounds = (e.currentTarget as HTMLElement).getBoundingClientRect()
    if (e.clientX >= bounds.left && e.clientX <= bounds.right && e.clientY >= bounds.top && e.clientY <= bounds.bottom) {
      suppressTabClickUntil = Date.now() + 500
      switchMode(nextMode)
    }
  }

  function suppressFollowupClick(e: MouseEvent): boolean {
    if (e.detail === 0 || Date.now() > suppressTabClickUntil) return false
    suppressTabClickUntil = 0
    e.preventDefault()
    e.stopPropagation()
    return true
  }

  function handleOverlayKeyDown(e: KeyboardEvent): void {
    if (e.key === 'Escape') { e.preventDefault(); onClose?.() }
  }

  function stopEvent(e: MouseEvent | KeyboardEvent): void {
    if ('key' in e && e.key === 'Escape') return  // 让 Escape 能穿透关闭
    e.stopPropagation()
  }
</script>

{#if showLogin}
  <div class="login-overlay" transition:fade={{ duration: 200 }} role="button" tabindex="0" aria-label="关闭登录窗口" onclick={(e) => { if (!suppressFollowupClick(e)) onClose?.() }} onkeydown={handleOverlayKeyDown}>
    <div class="login-card" data-bottom-panel transition:desktopPanel use:dialogFocus={() => onClose?.()} use:desktopFeedback role="dialog" tabindex="-1" aria-modal="true" aria-label="登录" onclick={stopEvent} onkeydown={stopEvent}>
      <SheetHandle label="收起登录面板" onClose={() => onClose?.()} />
      <button class="close-btn" type="button" onclick={onClose} aria-label="关闭">✕</button>

      <div class="login-header">
        <h2>登录</h2>
      </div>

      <div class="login-groups" role="group" aria-label="登录方式">
        {#each loginGroups as group (group.id)}
          <div class="login-group login-group--{group.id}">
            <span class="login-group__label">{group.label}</span>
            <div class="login-group__chips">
              {#each group.modes as option (option.id)}
                <button
                  class="chip"
                  type="button"
                  class:active={mode === option.id}
                  aria-pressed={mode === option.id}
                  onpointerdown={holdTabFocus}
                  onpointerup={(e) => releaseTabFocus(e, option.id)}
                  onpointercancel={() => tabPointer = null}
                  onclick={(e) => { if (!suppressFollowupClick(e)) switchMode(option.id) }}
                >{option.label}</button>
              {/each}
            </div>
          </div>
        {/each}
      </div>

      <div class="login-body">
        {#if mode === 'device'}
          <DevicePairing role="receive" onComplete={() => { onLoginSuccess?.(); onClose?.() }} />
        {:else if mode === 'zt'}
          <ZtAccountForm onDone={() => { onLoginSuccess?.(); onClose?.() }} />
        {:else if mode === 'qr'}
          <div class="qr-section">
            <div class="qr-frame">
              {#if qrImg}
                <img class="qr-img" src={qrImg} alt="网易云音乐登录二维码" decoding="async" />
              {:else if qrStatus && !error}
                  <Spinner size="lg" />
              {:else}
                <span class="qr-unavailable" aria-hidden="true">⌁</span>
              {/if}
            </div>
            {#if qrStatus}
              <p class="qr-status" role="status">{qrStatus}</p>
            {/if}
            {#if qrImg}
              {#if qrUrl}<details class="qr-fallback"><summary>无法扫码？查看登录链接</summary><span class="qr-url-fallback">{qrUrl}</span></details>{/if}
              <button class="retry-btn" onclick={startQr}>刷新二维码</button>
            {/if}
            {#if error}
              <p class="login-error">{error}</p>
              <button class="retry-btn" onclick={startQr}>重新获取二维码</button>
            {/if}
          </div>

        {:else if mode === 'bili'}
          <div class="qr-section">
            {#if biliName}
              <p class="qr-status" role="status">B 站已连接：{biliName}</p>
              <button class="retry-btn" onclick={() => onClose?.()}>完成</button>
            {:else}
              <div class="qr-frame">
                {#if biliQr}
                  <img class="qr-img" src={biliQr} alt="B 站登录二维码" decoding="async" />
                {:else if biliStatus && !biliError}
                  <Spinner size="lg" />
                {:else}
                  <span class="qr-unavailable" aria-hidden="true">⌁</span>
                {/if}
              </div>
              {#if biliStatus}<p class="qr-status" role="status">{biliStatus}</p>{/if}
              {#if biliError}<p class="login-error">{biliError}</p>{/if}
              {#if biliError || biliStatus.includes('过期')}
                <button class="retry-btn" onclick={() => void startBili()}>重新获取二维码</button>
              {/if}
            {/if}
          </div>

        {:else if mode === 'phone'}
          <div class="form">
            <label>手机号<input class="input" type="tel" autocomplete="tel" placeholder="请输入手机号" bind:value={phone} bind:this={phoneInput} /></label>
            <label>密码<input class="input" type="password" autocomplete="current-password" placeholder="请输入密码" bind:value={password} onkeydown={(e) => e.key === 'Enter' && !processing && handleLogin()} /></label>
            {#if error}<p class="login-error">{error}</p>{/if}
            <button class="login-btn" onclick={handleLogin} disabled={processing}>
              {processing ? '登录中...' : '登录'}
            </button>
          </div>

        {:else if mode === 'email'}
          <div class="form">
            <label>邮箱<input class="input" type="email" autocomplete="username" placeholder="请输入邮箱" bind:value={email} bind:this={emailInput} /></label>
            <label>密码<input class="input" type="password" autocomplete="current-password" placeholder="请输入密码" bind:value={password} onkeydown={(e) => e.key === 'Enter' && !processing && handleLogin()} /></label>
            {#if error}<p class="login-error">{error}</p>{/if}
            <button class="login-btn" onclick={handleLogin} disabled={processing}>
              {processing ? '登录中...' : '登录'}
            </button>
          </div>
        {/if}
      </div>
    </div>
  </div>
{/if}

<style>
  .login-overlay {
    position: fixed; inset: 0; z-index: 600;
    display: flex; align-items: center; justify-content: center;
    background: rgba(0,0,0,0.5);
  }
  .login-card {
    background: var(--bg-elevated);
    border: 1px solid var(--border);
    border-radius: var(--radius-xl);
    padding: 32px 32px 28px;
    width: 384px;
    max-width: 90vw;
    position: relative;
    box-shadow: var(--shadow-lg);
  }
  .close-btn {
    position: absolute; top: 16px; right: 16px;
    width: 36px; height: 36px; display: grid; place-items: center; border-radius: 50%;
    font-size: 18px; color: var(--text-secondary); background: transparent; border: none; cursor: pointer;
  }
  .close-btn:hover { color: var(--text); background: var(--bg-elevated); }
  .login-header { display: flex; align-items: center; min-height: 42px; margin-bottom: 20px; padding-right: 42px; }
  .login-header h2 { font-size: 21px; font-weight: 700; margin: 0; }
  /* 标签一列、胶囊一列，三组只占三行，不再各自撑出一整段空白 */
  .login-groups { display: grid; grid-template-columns: auto minmax(0, 1fr); align-items: start; gap: 10px 10px; margin-bottom: 22px; }
  .login-group { display: contents; }
  /* --group 用于圆点/边框等装饰色；--group-ink 是给文字用的加深版，保证对比度 */
  .login-group--netease { --group: var(--accent); --group-ink: var(--accent); }
  .login-group--zheting { --group: #2f7cf6; --group-ink: #1f63d0; }
  .login-group--zt { --group: #0e9f8a; --group-ink: #0a7a6a; }
  .login-group--bili { --group: #fb7299; --group-ink: #c9335f; }
  .login-group__label { display: inline-flex; align-items: center; gap: 6px; padding-top: 10px; color: var(--text-secondary); font-size: 12px; white-space: nowrap; }
  .login-group__label::before { content: ''; width: 6px; height: 6px; border-radius: 50%; background: var(--group); }
  .login-group__chips { display: flex; flex-wrap: wrap; gap: 6px; }
  .chip {
    flex: 0 0 auto; padding: 9px 12px; white-space: nowrap;
    border: 1px solid var(--border); border-radius: 999px; background: var(--bg-surface);
    color: var(--text-secondary); font-size: 13px; font-weight: 500; cursor: pointer;
    transition: background-color 150ms, color 150ms, border-color 150ms;
  }
  .chip:hover { color: var(--text); border-color: color-mix(in srgb, var(--group) 45%, var(--border)); }
  .chip.active { border-color: color-mix(in srgb, var(--group) 60%, transparent); background: color-mix(in srgb, var(--group) 12%, var(--bg-surface)); color: var(--group-ink); }
  .qr-section { text-align: center; padding: 4px 0 0; }
  .qr-frame { width: min(220px, 100%); aspect-ratio: 1; margin: 0 auto; display: grid; place-items: center; padding: 12px; border-radius: var(--radius-lg); background: #fff; border: 1px solid var(--border); box-shadow: 0 8px 24px color-mix(in srgb, var(--text) 5%, transparent); }
  .qr-img { width: 100%; height: 100%; display: block; }
  .qr-unavailable { color: #888; font-size: 32px; }
  .qr-status { margin-top: 14px; font-size: 13px; color: var(--text-secondary); }
  .qr-fallback { margin-top: 12px; font-size: 11px; color: var(--text-secondary); }
  .qr-fallback summary { cursor: pointer; }
  :global(html.mobile-runtime) .qr-fallback summary { list-style: none; }
  .qr-url-fallback { display: block; font-size: 10px; word-break: break-all; color: var(--text-disabled); margin-top: 4px; user-select: all; }
  .retry-btn { margin-top: 12px; padding: 6px 20px; border-radius: var(--radius-lg); font-size: 12px; color: var(--accent); background: var(--accent-bg); border: none; cursor: pointer; transition: opacity 0.15s; }
  .retry-btn:hover { opacity: 0.8; }
  .form { display: flex; flex-direction: column; gap: 16px; }
  .form label { display: flex; flex-direction: column; gap: 8px; font-size: 13px; font-weight: 500; color: var(--text-secondary); }
  .input {
    width: 100%; padding: 12px 14px; border-radius: var(--radius-md);
    background: var(--bg-elevated); border: 1px solid var(--border);
    color: var(--text); font-size: 14px; outline: none;
    transition: border-color 0.2s;
  }
  .input:focus { border-color: var(--accent); }
  .login-btn {
    margin-top: 4px; padding: 12px; border-radius: 999px;
    background: var(--accent); color: #fff;
    font-size: 14px; font-weight: 500;
    transition: opacity 0.15s; border: none; cursor: pointer;
  }
  .login-btn:hover { opacity: 0.9; }
  .login-btn:disabled { opacity: 0.5; cursor: default; }
  .login-error { font-size: 12px; color: #ff4444; text-align: center; margin-top: 8px; }
  .close-btn:focus-visible, .chip:focus-visible, .retry-btn:focus-visible, .login-btn:focus-visible, .qr-fallback summary:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; }
  .login-group--zheting .chip:focus-visible { outline-color: #2f7cf6; }
  .login-group--zt .chip:focus-visible { outline-color: #0e9f8a; }
  .login-group--bili .chip:focus-visible { outline-color: #d8356b; }
  :global(html.mobile-runtime) .login-card { background: var(--bg-surface); }
  /* 移动端跟播放器那些面板一样从底栏位置滑上来，带把手 */
  :global(html.mobile-runtime) .login-overlay { align-items: end; padding: 0; }
  :global(html.mobile-runtime) .login-card {
    width: 100%; max-width: 760px; max-height: calc(var(--mobile-viewport-height, 100vh) - 24px);
    margin-inline: auto; overflow-y: auto; padding: 0 20px calc(20px + env(safe-area-inset-bottom));
    border-radius: var(--radius-lg) var(--radius-lg) 0 0; box-shadow: var(--shadow-xl);
  }
  :global(html.mobile-runtime) .login-card .login-header { margin-top: 4px; }
  :global(html.mobile-runtime) .login-card .chip.active { box-shadow: 0 2px 8px rgba(0,0,0,0.06); }
  :global(html.mobile-runtime) .login-card .close-btn { background: transparent; } :global(html.mobile-runtime) .login-card .chip { display: inline-flex; align-items: center; min-height: 44px; }
  :global(html.mobile-runtime) .login-header { min-height: 36px; margin-bottom: 10px; } :global(html.mobile-runtime) .login-groups { gap: 6px 8px; margin-bottom: 14px; } :global(html.mobile-runtime) .login-group__label { padding-top: 12px; } :global(html.mobile-runtime) .qr-frame { width: min(200px, 64vw); padding: 10px; } :global(html.mobile-runtime) .qr-status { margin-top: 10px; }
  @media (prefers-reduced-motion: reduce) { .chip, .input, .retry-btn, .login-btn { transition: none; } }
</style>
