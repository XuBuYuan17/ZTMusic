<script lang="ts">
  let { service, label, connected, detail = '', onOpen, pressed, class: className = '' }: {
    service: string
    label: string
    connected: boolean
    detail?: string
    onOpen?: () => void
    pressed?: boolean
    class?: string
  } = $props()
</script>

{#snippet status()}
  <i class:off={!connected} aria-hidden="true"></i>{label} · {connected ? '已连接' : '未连接'}{#if detail}<span class="connection-chip__detail">{detail}</span>{/if}
{/snippet}

{#if onOpen}
  <button type="button" class={`connection-chip ${className}`} class:connected data-service={service} aria-pressed={pressed} onclick={onOpen}>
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
  .connection-chip__detail { color: var(--text-tertiary); font-family: var(--font-mono); font-size: 10px; font-variant-numeric: tabular-nums; }
  button:hover { border-color: var(--border-strong); color: var(--text); }
  button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (pointer: coarse) { button.connection-chip { min-height: var(--control-touch, 44px); } }
</style>
