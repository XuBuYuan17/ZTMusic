<script lang="ts">
  import Icon from './ui/Icon.svelte'

  let { class: className = '', songName, onOpen }: {
    class?: string
    songName: string
    onOpen: (event: MouseEvent) => void
  } = $props()
</script>

<button
  class={`song-more-button ${className}`}
  type="button"
  aria-label={`更多操作：${songName}`}
  onkeydown={(event) => event.stopPropagation()}
  onclick={(event) => { event.stopPropagation(); onOpen(event) }}
>
  <span class="song-more-icon" aria-hidden="true"><Icon name="more" size={20} /></span>
</button>

<style>
  .song-more-button { position: relative; display: grid; place-items: center; width: 44px; height: 44px; border-radius: var(--radius-md); color: var(--text-secondary); background: transparent; }
  .song-more-button:hover { background: var(--bg-hover); color: var(--text); }
  .song-more-button:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .song-more-icon { display: grid; rotate: 90deg; }
</style>
