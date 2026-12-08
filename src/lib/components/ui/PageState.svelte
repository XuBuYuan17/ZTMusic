<script lang="ts">
  import Icon from './Icon.svelte'
  import Spinner from '../Spinner.svelte'
  let { kind = 'empty', message, detail = '', icon = 'empty', onRetry, retrying = false, compact = false, class: className = '' }: {
    kind?: 'loading' | 'empty' | 'error'
    message: string
    detail?: string
    icon?: string
    onRetry?: () => void
    retrying?: boolean
    compact?: boolean
    class?: string
  } = $props()
</script>

<div class={`zt-page-state ${className}`} class:compact data-state={kind} aria-busy={kind === 'loading' || retrying}>
  <div class="state-copy" role={kind === 'error' ? 'alert' : 'status'}>
    {#if kind === 'loading'}
      <span class="state-icon" aria-hidden="true"><Spinner size="sm" /></span>
    {:else}
      <span class="state-icon" aria-hidden="true"><Icon name={icon} size={compact ? 24 : 40} strokeWidth={1.4} /></span>
    {/if}
    <div class="state-text">
      <p>{message}</p>
      {#if detail}<small>{detail}</small>{/if}
    </div>
  </div>
  {#if kind === 'error' && onRetry}
    <button type="button" onclick={onRetry} disabled={retrying}>{retrying ? '正在重试…' : '重试'}</button>
  {/if}
</div>

<style>
  .zt-page-state { display:grid; place-content:center; justify-items:center; gap:var(--space-3); min-width:0;
    min-height:240px; padding:var(--space-6); color:var(--text-secondary); text-align:center; }
  .state-copy { display:grid; justify-items:center; gap:var(--space-3); min-width:0; }
  .state-icon { display:grid; place-items:center; color:var(--text-tertiary); }
  .state-text { min-width:0; overflow-wrap:anywhere; }
  p { margin:0; font-size:14px; line-height:1.5; }
  small { display:block; margin-top:4px; color:var(--text-tertiary); font-size:12px; line-height:1.5; }
  .compact { min-height:0; display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between;
    gap:var(--space-2); padding:var(--space-3); border:1px solid var(--border); border-radius:var(--radius-md); text-align:left; }
  .compact .state-copy { display:flex; align-items:center; gap:var(--space-2); flex:1; }
  .compact .state-icon { flex:none; }
  button { min-height:36px; padding:0 var(--space-4); border:1px solid var(--border); border-radius:999px;
    background:var(--bg-surface); color:var(--text); font:inherit; font-size:13px; cursor:pointer; }
  button:not(:disabled):hover { background:var(--bg-hover); }
  button:disabled { opacity:.5; cursor:default; }
  button:focus-visible { outline:2px solid var(--accent); outline-offset:2px; }
  @media(pointer:coarse) { button { min-height:var(--control-touch,44px); } }
</style>
