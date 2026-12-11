<script lang="ts">
  import Icon from './Icon.svelte'
  import MoreButton from './MoreButton.svelte'
  let { icon, label, onclick, disabled = false, pressed, size = 18, class: className = '' }: {
    icon: string
    label: string
    onclick: () => void
    disabled?: boolean
    pressed?: boolean
    size?: number
    class?: string
  } = $props()
</script>

{#if icon === 'more'}
  <MoreButton {label} {disabled} onOpen={onclick} class={`page-icon-action ${className}`} />
{:else}
  <button type="button" class={`page-icon-action ${className}`} class:active={pressed === true} aria-label={label}
    title={label} aria-pressed={pressed} {disabled} {onclick}>
    <Icon name={icon} {size} />
  </button>
{/if}

<style>
  .page-icon-action {
    flex: none; display: grid; place-items: center;
    width: var(--page-action-size, 36px); height: var(--page-action-size, 36px);
    padding: 0; border: 0; border-radius: 50%; background: transparent;
    color: var(--text-secondary); cursor: pointer;
  }
  @media (hover: hover) and (pointer: fine) {
    .page-icon-action:not(:disabled):hover { background: var(--bg-hover); color: var(--text); }
  }
  .page-icon-action.active { background: var(--bg-hover); color: var(--text); }
  .page-icon-action:disabled { opacity: .45; cursor: default; }
  .page-icon-action:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (prefers-reduced-motion: no-preference) {
    .page-icon-action { transition: scale var(--motion-press) var(--ease-out); }
    .page-icon-action:not(:disabled):active { scale: var(--motion-press-scale); }
  }
</style>
