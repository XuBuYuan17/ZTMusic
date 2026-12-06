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
  /* 只让三个点自己反应：悬停变深、按下缩一下。按钮本身不加底色/阴影，
     否则触摸后 :hover 会残留一块圆角方块 */
  .song-more-button:hover { color: var(--text); }
  .song-more-button:active .song-more-icon { scale: .86; }
  .song-more-button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .song-more-icon { display: grid; rotate: 90deg; }
  @media (prefers-reduced-motion: no-preference) {
    .song-more-icon { transition: scale 120ms ease-out; }
  }
</style>
