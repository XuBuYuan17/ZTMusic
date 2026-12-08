<script lang="ts">
  import Icon from './Icon.svelte'

  let { class: className = '', label = '更多操作', open, controls,
    overlay = false, element = $bindable(null), onOpen }: {
    class?: string
    label?: string
    open?: boolean
    controls?: string
    overlay?: boolean
    element?: HTMLButtonElement | null
    onOpen: (event: MouseEvent) => void
  } = $props()
</script>

<button
  type="button"
  class={`zt-more-button ${overlay ? 'zt-more-button--overlay' : ''} ${open ? 'active' : ''} ${className}`}
  aria-label={label}
  aria-expanded={open}
  aria-controls={controls}
  aria-haspopup="menu"
  bind:this={element}
  onkeydown={(event) => event.stopPropagation()}
  onclick={(event) => { event.stopPropagation(); onOpen(event) }}
>
  <span class="zt-more-glyph song-more-icon" aria-hidden="true"><Icon name="more" size={20} /></span>
</button>
