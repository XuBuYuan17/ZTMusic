<script lang="ts">
  import { onMount, onDestroy } from 'svelte'
  import { invoke } from '@tauri-apps/api/core'
  import QRCode from 'qrcode'
  import { isTauriRuntime } from '../utils/runtime.ts'

  type Status = { status: string; name: string | null }
  let account = $state('')
  let qr = $state('')
  let message = $state('')
  let busy = $state(false)
  let generation: number | null = null
  let requestId = 0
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
    await cancel()
    await invoke('bili_logout')
    account = ''
    message = '已退出 B 站账号'
    busy = false
  }

  onMount(() => {
    if (available) void invoke<Status>('bili_session').then(result => { if (alive) account = result.name || '' }).catch(() => { if (alive) message = '无法读取 B 站账号状态' })
  })
  onDestroy(() => { alive = false; void cancel().catch(() => {}) })
</script>

<section class="bili-settings" aria-labelledby="bili-heading">
  <h3 id="bili-heading">B 站账号 · 实验性</h3>
  {#if !available}
    <p>浏览器版本暂不支持 B 站登录，请使用客户端。</p>
  {:else}
    <p>{account ? `已登录：${account}` : '未登录'}。B 站与网易云账号分别管理。</p>
    <p>当前登录仅在应用运行期间保存，关闭应用后需要重新登录。</p>
    {#if qr}<img src={qr} alt="B 站登录二维码" width="220" height="220" />{/if}
    {#if message}<p role="status">{message}</p>{/if}
    {#if busy}<button type="button" onclick={() => { void cancel().then(() => { busy = false; message = '已取消登录' }) }}>取消</button>
    {:else}<button type="button" onclick={() => void start()}>{account ? '切换 B 站账号' : '扫码登录'}</button>{/if}
    {#if account}<button type="button" onclick={() => void logout()}>退出 B 站账号</button>{/if}
  {/if}
</section>

<style>
  .bili-settings { display: grid; gap: 10px; padding: 16px; }
  .bili-settings h3, .bili-settings p { margin: 0; }
  .bili-settings p { color: var(--text-secondary); font-size: 13px; }
  .bili-settings button { justify-self: start; padding: 8px 14px; border-radius: var(--radius-md); background: var(--bg-surface); color: var(--text); }
  .bili-settings img { border-radius: var(--radius-md); background: white; }
</style>
