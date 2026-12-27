<script lang="ts">
  import { ztAccount } from '../stores/zt-account.svelte.ts'
  import { ztSync } from '../stores/zt-sync.svelte.ts'

  let { onDone }: { onDone?: () => void } = $props()

  type FormMode = 'login' | 'register'
  let formMode = $state<FormMode>('login')
  let email = $state('')
  let password = $state('')
  let inviteCode = $state('')
  let busy = $state(false)
  let error = $state('')

  function switchFormMode(next: FormMode): void {
    if (busy || formMode === next) return
    formMode = next
    error = ''
  }

  async function submit(): Promise<void> {
    if (busy) return
    const mail = email.trim()
    const code = inviteCode.trim()
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(mail)) { error = '请输入有效的邮箱'; return }
    if (!password) { error = '请输入密码'; return }
    if (formMode === 'register' && password.length < 8) { error = '密码至少 8 位'; return }
    if (formMode === 'register' && !code) { error = '请输入邀请码'; return }
    busy = true
    error = ''
    try {
      if (formMode === 'register') await ztAccount.register(mail, password, code)
      else await ztAccount.login(mail, password)
      password = ''
      inviteCode = ''
      ztSync.onAccountChanged()
      onDone?.()
    } catch (e) {
      error = e instanceof Error ? e.message : '操作失败，请稍后再试'
    } finally {
      busy = false
    }
  }
</script>

<div class="zt-form">
  <div class="zt-form__tabs" role="group" aria-label="ZT 账户操作">
    <button type="button" class:active={formMode === 'login'} aria-pressed={formMode === 'login'} onclick={() => switchFormMode('login')}>登录</button>
    <button type="button" class:active={formMode === 'register'} aria-pressed={formMode === 'register'} onclick={() => switchFormMode('register')}>邀请码注册</button>
  </div>
  <form onsubmit={(event) => { event.preventDefault(); void submit() }}>
    <label>邮箱<input class="zt-form__input" type="email" autocomplete="username" placeholder="name@example.com" bind:value={email} /></label>
    <label>密码<input class="zt-form__input" type="password" autocomplete={formMode === 'login' ? 'current-password' : 'new-password'} placeholder={formMode === 'register' ? '至少 8 位' : '请输入密码'} bind:value={password} /></label>
    {#if formMode === 'register'}
      <label>邀请码<input class="zt-form__input" type="text" autocomplete="off" placeholder="请输入邀请码" bind:value={inviteCode} /></label>
      <p class="zt-form__hint">邀请码由管理员发放，每个邀请码只能注册一个账号。</p>
    {/if}
    {#if error}<p class="zt-form__error" role="alert">{error}</p>{/if}
    <button class="zt-form__submit" type="submit" disabled={busy}>
      {busy ? '请稍候…' : formMode === 'login' ? '登录 ZT 账户' : '注册并登录'}
    </button>
  </form>
</div>

<style>
  .zt-form { display: grid; gap: 14px; width: 100%; max-width: 420px; }
  .zt-form__tabs { display: inline-flex; justify-self: start; gap: 2px; padding: 3px; border-radius: 999px; background: var(--bg-elevated); }
  .zt-form__tabs button { padding: 7px 14px; border: 0; border-radius: 999px; background: transparent; color: var(--text-secondary); font: inherit; font-size: 13px; cursor: pointer; }
  .zt-form__tabs button.active { background: var(--bg-surface); color: var(--text); box-shadow: 0 1px 3px rgb(0 0 0 / .12); }
  form { display: grid; gap: 12px; }
  label { display: grid; gap: 6px; font-size: 13px; font-weight: 500; color: var(--text-secondary); }
  .zt-form__input { width: 100%; box-sizing: border-box; padding: 11px 13px; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-elevated); color: var(--text); font: inherit; font-size: 14px; font-weight: 400; outline: none; transition: border-color .2s; }
  .zt-form__input:focus { border-color: var(--accent); }
  .zt-form__hint { margin: -4px 0 0; font-size: 12px; line-height: 1.5; color: var(--text-secondary); }
  .zt-form__error { margin: 0; font-size: 12px; color: var(--danger); text-align: center; }
  .zt-form__submit { margin-top: 2px; padding: 12px; border: 0; border-radius: 999px; background: var(--accent); color: #fff; font: inherit; font-size: 14px; font-weight: 500; cursor: pointer; transition: opacity .15s; }
  .zt-form__submit:hover { opacity: .9; }
  .zt-form__submit:disabled { opacity: .5; cursor: default; }
  .zt-form__tabs button:focus-visible, .zt-form__input:focus-visible, .zt-form__submit:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (prefers-reduced-motion: reduce) { .zt-form__input, .zt-form__submit { transition: none; } }
</style>
