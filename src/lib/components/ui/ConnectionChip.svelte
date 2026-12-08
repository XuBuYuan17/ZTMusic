<script lang="ts">
  let { service, label, connected, onOpen, class: className = '' }: {
    service: string
    label: string
    connected: boolean
    onOpen?: () => void
    class?: string
  } = $props()
</script>

{#snippet status()}
  <i class:off={!connected} aria-hidden="true"></i>{label} · {connected ? '已连接' : '未连接'}
{/snippet}

{#if onOpen}
  <button type="button" class={`connection-chip ${className}`} class:connected data-service={service} onclick={onOpen}>
    {@render status()}
  </button>
{:else}
  <span class={`connection-chip ${className}`} class:connected data-service={service}>{@render status()}</span>
{/if}

<style>
  .connection-chip {
    display: inline-flex; align-items: center; gap: 6px; min-height: 28px;
    max-width: 100%; padding: 2px 9px; border: 1px solid var(--border); border-radius: 999px;
    background: var(--bg-layer); color: var(--text-secondary); font-size: 11px; text-align: left;
    overflow-wrap: anywhere;
  }
  .connected { background: color-mix(in srgb, var(--service-color, #22a36b) 12%, var(--bg-surface)); }
  [data-service="bilibili"] { --service-color: #e46c9c; }
  i { flex: none; width: 6px; height: 6px; border-radius: 50%; background: var(--service-color, #22a36b); }
  i.off { background: var(--text-tertiary); }
  button:hover { border-color: var(--border-strong); color: var(--text); }
  button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (pointer: coarse) { button.connection-chip { min-height: var(--control-touch, 44px); } }
</style>
