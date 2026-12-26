<script lang="ts">
  import Icon from './Icon.svelte'

  let { class: className = '', label = '更多操作', open, controls, popup,
    overlay = false, disabled = false, element = $bindable(null), onOpen }: {
    class?: string
    label?: string
    open?: boolean
    controls?: string
    popup?: 'menu' | 'dialog'
    overlay?: boolean
    disabled?: boolean
    element?: HTMLButtonElement | null
    onOpen: (event: MouseEvent) => void
  } = $props()
</script>

<button
  type="button"
  {disabled}
  class={`zt-more-button ${overlay ? 'zt-more-button--overlay' : ''} ${open ? 'active' : ''} ${className}`}
  aria-label={label}
  aria-expanded={open}
  aria-controls={controls}
  aria-haspopup={popup}
  bind:this={element}
  onkeydown={(event) => event.stopPropagation()}
  onclick={(event) => { event.stopPropagation(); onOpen(event) }}
>
  <span class="zt-more-glyph song-more-icon" aria-hidden="true"><Icon name="more" size={20} /></span>
</button>

<style>
  /* Keep behavior and presentation with the primitive; external role classes
     only adapt geometry. No new global override layer. */
  .zt-more-button { position: relative; flex: none; display: inline-grid; place-items: center;
    width: var(--control-touch); height: var(--control-touch); padding: 0;
    border: 0; border-radius: var(--radius-md); background: transparent;
    color: var(--text-secondary); cursor: pointer; }
  .zt-more-glyph { display: grid; place-items: center; transform: rotate(90deg); }
  .zt-more-glyph :global(svg) { width: var(--icon-action-size); height: var(--icon-action-size); transform: none; }
  .zt-more-button--overlay { color: rgb(255 255 255 / .92); background: rgb(255 255 255 / .12); border-radius: 50%; }
  .zt-more-button--overlay[aria-expanded="true"] { color: white; background: rgb(255 255 255 / .20); }
  @media (hover: hover) and (pointer: fine) {
    .zt-more-button:hover { color: var(--text); }
    .zt-more-button--overlay:hover { color: white; }
  }
  .zt-more-button:disabled { opacity: .45; cursor: default; }
  .zt-more-button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .zt-more-button--overlay:focus-visible { outline-color: rgb(255 255 255 / .78); }
  @media (prefers-reduced-motion: no-preference) {
    .zt-more-glyph { transition: scale var(--motion-press) var(--ease-out); }
    .zt-more-button:active .zt-more-glyph { scale: var(--motion-press-scale); }
  }
</style>
