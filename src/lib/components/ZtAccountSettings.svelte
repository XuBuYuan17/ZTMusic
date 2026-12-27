<script lang="ts">
  import { onMount } from 'svelte'
  import { ztAccount } from '../stores/zt-account.svelte.ts'
  import { ztSync } from '../stores/zt-sync.svelte.ts'
  import ZtAccountForm from './ZtAccountForm.svelte'

  let busy = $state(false)
  let toggleError = $state('')

  onMount(() => { ztSync.init() })

  const statusText = $derived.by(() => {
    if (!ztAccount.isLoggedIn) return ''
    if (!ztAccount.syncEnabled) return '已关闭'
    if (ztSync.status === 'syncing') return '同步中…'
    if (ztSync.status === 'error') return '同步失败'
    if (ztSync.status === 'pending') return '待同步'
    return ztSync.lastSyncAt ? '已同步' : '尚未同步'
  })

  const lastSyncLabel = $derived(ztSync.lastSyncAt ? formatSyncTime(ztSync.lastSyncAt) : '从未同步')

  function formatSyncTime(ms: number): string {
    const date = new Date(ms)
    const now = new Date()
    const time = date.toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit' })
    if (date.toDateString() === now.toDateString()) return `今天 ${time}`
    return date.toLocaleDateString('zh-CN', { month: '2-digit', day: '2-digit' }) + ` ${time}`
  }

  async function toggleSync(): Promise<void> {
    if (busy) return
    busy = true
    toggleError = ''
    try {
      await ztAccount.setSyncEnabled(!ztAccount.syncEnabled)
      ztSync.onEnabledChanged()
    } catch (error) {
      toggleError = error instanceof Error ? error.message : '同步开关保存失败，请稍后再试'
    } finally {
      busy = false
    }
  }

  function signOut(): void {
    ztAccount.logout()
    ztSync.onAccountChanged()
    toggleError = ''
  }
</script>

<section class="zt-settings" aria-label="ZT 账户设置">
  <div class="zt-settings__intro">
    <strong>ZT 账户</strong>
    <span>登录后可在多台哲听设备间同步偏好；新账号需使用邀请码注册。</span>
  </div>
  {#if ztAccount.isLoggedIn}
    <div class="zt-settings__account">
      <div class="zt-settings__who">
        <strong>{ztAccount.email}</strong>
        <span>{ztAccount.name ? `${ztAccount.name} · 已登录` : '已登录'}</span>
      </div>
      <button class="zt-settings__signout" type="button" onclick={signOut}>退出登录</button>
    </div>

    <div class="zt-sync" aria-label="跨设备同步">
      <div class="zt-sync__head">
        <div class="zt-sync__title">
          <strong>跨设备同步</strong>
          <span class="zt-sync__status" data-status={ztSync.status}>{statusText}</span>
        </div>
        <button class="zt-switch" type="button" role="switch" aria-checked={ztAccount.syncEnabled}
          aria-label="跨设备同步" disabled={busy} onclick={toggleSync}><span></span></button>
      </div>
      <p class="zt-sync__hint">同步主题、强调色与移动底栏布局，以及本地曲库的收藏、歌单和歌单曲目到同一 ZT 账户的其他设备；歌词绑定将在后续接入。</p>
      {#if ztAccount.syncEnabled}
        <div class="zt-sync__meta">
          <span>最近同步</span>
          <small>{lastSyncLabel}</small>
        </div>
        {#if ztSync.localSynced || ztSync.localPending > 0}
          <div class="zt-sync__meta">
            <span>本地曲库待同步</span>
            <small>{ztSync.localPending} 条</small>
          </div>
        {/if}
        {#if ztSync.error}<p class="zt-sync__error" role="alert">{ztSync.error}</p>{/if}
        {#if ztSync.localError}<p class="zt-sync__error" role="alert">本地曲库：{ztSync.localError}</p>{/if}
        <button class="zt-sync__button" type="button" disabled={ztSync.syncing}
          onclick={() => { void ztSync.syncNow({ manual: true }) }}>{ztSync.syncing ? '正在同步…' : '立即同步'}</button>
      {/if}
      {#if toggleError}<p class="zt-sync__error" role="alert">{toggleError}</p>{/if}
    </div>
  {:else}
    <ZtAccountForm />
  {/if}
</section>

<style>
  .zt-settings { display: grid; gap: 14px; padding: 18px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-surface); }
  .zt-settings__intro { display: grid; gap: 4px; }
  .zt-settings__intro span, .zt-settings__who span { color: var(--text-secondary); font-size: 12px; }
  .zt-settings__account { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  .zt-settings__who { display: grid; gap: 3px; min-width: 0; overflow-wrap: anywhere; }
  .zt-settings__signout { flex: none; min-height: 40px; padding: 0 12px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--danger); font: inherit; font-size: 13px; cursor: pointer; }
  .zt-settings__signout:hover { background: var(--bg-hover); }
  .zt-sync { display: grid; gap: 10px; padding-top: 14px; border-top: 1px solid var(--border); }
  .zt-sync__head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  .zt-sync__title { display: grid; gap: 3px; min-width: 0; }
  .zt-sync__title strong { font-size: 14px; font-weight: 500; }
  .zt-sync__status { color: var(--text-secondary); font-size: 12px; }
  .zt-sync__status[data-status="error"] { color: var(--danger); }
  .zt-sync__hint { margin: 0; color: var(--text-secondary); font-size: 12px; line-height: 1.5; }
  .zt-sync__meta { display: flex; align-items: center; justify-content: space-between; gap: 12px; color: var(--text-secondary); font-size: 12px; }
  .zt-sync__meta small { font-size: 12px; }
  .zt-sync__error { margin: 0; color: var(--danger); font-size: 12px; line-height: 1.5; }
  .zt-sync__button { min-height: 40px; padding: 0 16px; border: 0; border-radius: var(--radius-md); background: var(--accent-bg); color: var(--accent); font: inherit; font-size: 13px; font-weight: 500; cursor: pointer; justify-self: start; }
  .zt-sync__button:hover { background: var(--accent-bg-hover); }
  .zt-sync__button:disabled { opacity: .55; cursor: default; }
  .zt-switch { position: relative; flex: none; width: 46px; height: 28px; padding: 0; border: 0; border-radius: 999px; background: var(--bg-hover); cursor: pointer; transition: background-color .16s ease; }
  .zt-switch span { position: absolute; top: 3px; left: 3px; width: 22px; height: 22px; border-radius: 50%; background: #fff; box-shadow: 0 1px 3px rgb(0 0 0 / .25); transition: transform .18s ease; }
  .zt-switch[aria-checked="true"] { background: var(--accent); }
  .zt-switch[aria-checked="true"] span { transform: translateX(18px); }
  .zt-switch:disabled { opacity: .55; cursor: default; }
  .zt-settings__signout:focus-visible, .zt-sync__button:focus-visible, .zt-switch:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (prefers-reduced-motion: reduce) { .zt-switch, .zt-switch span { transition: none; } }
</style>
