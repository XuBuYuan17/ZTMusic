<script lang="ts">
  import { ztAccount } from '../stores/zt-account.svelte.ts'
  import ZtAccountForm from './ZtAccountForm.svelte'
</script>

<section class="zt-settings" aria-label="ZT 账户设置">
  <div class="zt-settings__intro">
    <strong>ZT 账户</strong>
    <span>登录后可在多台哲听设备间同步数据；新账号需使用邀请码注册。</span>
  </div>
  {#if ztAccount.isLoggedIn}
    <div class="zt-settings__account">
      <div class="zt-settings__who">
        <strong>{ztAccount.email}</strong>
        <span>已登录</span>
      </div>
      <button class="zt-settings__signout" type="button" onclick={() => ztAccount.logout()}>退出登录</button>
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
  .zt-settings__signout:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
