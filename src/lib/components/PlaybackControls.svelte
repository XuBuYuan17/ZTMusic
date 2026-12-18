<script lang="ts">
  import type { PlayMode } from '../types/player.ts'
  import Icon from './ui/Icon.svelte'
  import LoadingIndicator from './LoadingIndicator.svelte'

  let {
    /** 'compact' (PlayerBar) | 'lyrics' (LyricsPage with large circular buttons) */
    variant = 'compact',
    playDisabled = undefined,
    onmodechange,
    size = 'md',
    mode = 'list',
    playing = false,
    loading = false,
    error = '',
    disabled = false,
    onshuffle,
    onprev,
    onplaypause,
    onnext,
    onrepeat,
    onqueue,
    showQueue = false,
    showQueueButton = true,
  }: {
    variant?: 'compact' | 'lyrics' | 'mobile'
    playDisabled?: boolean
    onmodechange?: (mode: PlayMode) => void
    size?: 'sm' | 'md' | 'lg'
    mode?: PlayMode
    playing?: boolean
    loading?: boolean
    error?: string
    disabled?: boolean
    onshuffle?: () => void
    onprev?: () => void
    onplaypause?: () => void
    onnext?: () => void
    onrepeat?: () => void
    onqueue?: () => void
    showQueue?: boolean
    showQueueButton?: boolean
  } = $props()

  let isLyrics = $derived(variant === 'lyrics')
  let mobile = $derived(variant === 'mobile')
  let appleIcons = $derived(mobile || isLyrics)
  let sz = $derived(isLyrics ? 32 : size === 'sm' ? 22 : 24)
  let playSize = $derived(isLyrics ? 36 : size === 'lg' ? 28 : 26)
  let gap = $derived(size === 'lg' ? '1rem' : '0.5rem')

  let btnClass = $derived(mobile ? 'am-ctrl-btn' : isLyrics ? 'ly-ctrl-btn' : 'pc-btn')
  let playClass = $derived(mobile ? 'am-play-btn' : isLyrics ? 'ly-play-btn' : 'pc-btn pc-btn--play')

  const modeLabels: Record<PlayMode, string> = {
    list: '顺序播放',
    repeat: '单曲循环',
    shuffle: '随机播放'
  }

  // Mode cycle: list -> repeat -> shuffle -> list
  function handleClick(event: MouseEvent, action?: () => void): void {
    event.preventDefault()
    event.stopPropagation()
    action?.()
  }

  function cycleMode(): void {
    let nextMode: PlayMode = mode
    if (mode === 'list') nextMode = 'repeat'
    else if (mode === 'repeat') nextMode = 'shuffle'
    else nextMode = 'list'

    if (onmodechange) { onmodechange(nextMode); return }

    // Trigger appropriate callback
    if (nextMode === 'repeat') {
      onrepeat?.()
    } else if (nextMode === 'shuffle') {
      onshuffle?.()
    } else {
      // Go back to list mode - turn off both
      if (mode === 'repeat') onrepeat?.()
      else if (mode === 'shuffle') onshuffle?.()
    }

    // 播放模式的提示交给 PlayerHud（盯 player.mode），这里不再自己造 toast
  }
</script>

<div class:pc={!mobile} class:am-play-row={mobile} class:ly-play-row={isLyrics} class:pc-disabled={!mobile && disabled} style:gap={isLyrics || mobile ? undefined : gap}>
  <!-- 播放模式循环按钮: list → repeat → shuffle → list -->
  <button class={btnClass} class:active={mode === 'repeat' || mode === 'shuffle'}
    onclick={(e) => handleClick(e, cycleMode)} aria-label={modeLabels[mode]}
    disabled={isLyrics ? false : disabled}>
    {#if appleIcons}
    {#if mode === 'shuffle'}
      <svg viewBox="0 0 640 640" fill="currentColor" class="am-icon am-icon--fill">
        <path d="M467.8 98.4c12-5 25.7-2.2 34.9 6.9l64 64c6 6 9.4 14.1 9.4 22.6s-3.4 16.6-9.4 22.6l-64 64c-9.2 9.2-22.9 11.9-34.9 6.9S448 268.9 448 256v-32h-32c-10.1 0-19.6 4.7-25.6 12.8L358 280l-40-53.3l21.2-28.3c18.1-24.2 46.6-38.4 76.8-38.4h32v-32c0-12.9 7.8-24.6 19.8-29.6M218 360l40 53.3l-21.2 28.3C218.7 465.8 190.2 480 160 480H96c-17.7 0-32-14.3-32-32s14.3-32 32-32h64c10.1 0 19.6-4.7 25.6-12.8zm284.6 174.6c-9.2 9.2-22.9 11.9-34.9 6.9S448 524.9 448 512v-32h-32c-30.2 0-58.7-14.2-76.8-38.4L185.6 236.8c-6-8.1-15.5-12.8-25.6-12.8H96c-17.7 0-32-14.3-32-32s14.3-32 32-32h64c30.2 0 58.7 14.2 76.8 38.4l153.6 204.8c6 8.1 15.5 12.8 25.6 12.8h32v-32c0-12.9 7.8-24.6 19.8-29.6s25.7-2.2 34.9 6.9l64 64c6 6 9.4 14.1 9.4 22.6s-3.4 16.6-9.4 22.6l-64 64z"/>
      </svg>
    {:else}
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" class="am-icon am-icon--stroke">
        <path d="M4 12V9a3 3 0 0 1 3-3h13m-3-3l3 3l-3 3m3 3v3a3 3 0 0 1-3 3H4m3 3l-3-3l3-3"/>
      </svg>
    {/if}
    {:else if mode === 'shuffle'}
      <Icon name="shuffle-lg" size={sz} fill="currentColor" />
    {:else}
      <Icon name="repeat" size={sz} strokeWidth={2.2} />
    {/if}
  </button>

  <!-- 上一首 -->
  <button class={btnClass} onclick={(e) => handleClick(e, onprev)} aria-label="上一首" disabled={isLyrics ? false : disabled}>
    {#if appleIcons}
    <svg viewBox="0 0 24 24" fill="currentColor" class="am-icon am-icon--fill" aria-hidden="true">
      <path d="M2.5 9.402c-2 1.155-2 4.041 0 5.196l9 5.196c1.515.875 3.317.259 4.102-1.096l1.898 1.096c2 1.155 4.5-.288 4.5-2.598V6.804c0-2.31-2.5-3.753-4.5-2.598l-1.898 1.096c-.785-1.355-2.587-1.971-4.102-1.096zM16 7.382v9.237l2.5 1.443a1 1 0 0 0 1.5-.866V6.804a1 1 0 0 0-1.5-.866z" fill-rule="evenodd" clip-rule="evenodd"/>
    </svg>
    {:else}<Icon name="prev" size={sz} fill="currentColor" />{/if}
  </button>

  <!-- 播放/暂停 -->
  <button class={playClass} class:playing={appleIcons && playing} class:is-loading={appleIcons && loading} onclick={(e) => handleClick(e, onplaypause)} aria-label={error ? '重试播放' : loading ? '取消等待播放' : playing ? '暂停' : '播放'} aria-busy={loading} disabled={playDisabled ?? (isLyrics ? false : disabled)}>
    {#if error}
      <Icon name="refresh" size={playSize} />
    {:else if appleIcons}
      <span class="play-glyph">
        <svg viewBox="0 0 24 24" fill="currentColor" class="am-icon am-icon--play am-pause-symbol" aria-hidden="true">
          <path d="M9 4H7a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h2a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2m8 0h-2a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h2a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2"/>
        </svg>
        <svg viewBox="0 0 24 24" fill="currentColor" class="am-icon am-icon--play am-play-symbol" aria-hidden="true">
          <path d="M19.5 14.598c2-1.155 2-4.041 0-5.196l-9-5.196C8.5 3.05 6 4.494 6 6.804v10.392c0 2.31 2.5 3.753 4.5 2.598z" fill-rule="evenodd" clip-rule="evenodd"/>
        </svg>
      </span>
      <span class="play-spinner" aria-hidden="true"><LoadingIndicator size={54} /></span>
    {:else if loading}
      <LoadingIndicator size={Math.max(26, playSize)} />
    {:else if playing}
      <Icon name="pause" size={playSize} fill="currentColor" />
    {:else}
      <Icon name="play" size={playSize} fill="currentColor" />
    {/if}
  </button>

  <!-- 下一首 -->
  <button class={btnClass} onclick={(e) => handleClick(e, onnext)} aria-label="下一首" disabled={isLyrics ? false : disabled}>
    {#if appleIcons}
    <svg viewBox="0 0 24 24" fill="currentColor" class="am-icon am-icon--fill" aria-hidden="true">
      <path d="M5.5 5.938a1 1 0 0 0-1.5.866v10.392a1 1 0 0 0 1.5.866L8 16.62V7.38zm2.898-.636L6.5 4.206l-.5.866l.5-.866C4.5 3.05 2 4.494 2 6.804v10.392c0 2.31 2.5 3.753 4.5 2.598l1.898-1.096c.785 1.355 2.587 1.971 4.102 1.096l9-5.196c2-1.155 2-4.041 0-5.196l-9-5.196c-1.515-.875-3.317-.259-4.102 1.096" fill-rule="evenodd" clip-rule="evenodd"/>
    </svg>
    {:else}<Icon name="next" size={sz} fill="currentColor" />{/if}
  </button>

  <!-- 歌词页：这一格放播放列表；其他布局保留播放列表按钮 -->
  {#if isLyrics}
    <button class={btnClass} class:active={showQueue} onclick={(e) => handleClick(e, onqueue)} aria-label="播放列表">
      <Icon name="list" size={sz} strokeWidth={2.2} />
    </button>
  {:else if showQueueButton}
    <button class={btnClass} class:active={showQueue} class:ly-queue-btn={!mobile} onclick={(e) => handleClick(e, onqueue)} aria-label="播放列表" disabled={mobile && disabled}>
      {#if mobile}
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linejoin="round" class="am-icon am-icon--stroke">
      <path stroke-linecap="round" d="M4 5h16M4 11h16M4 17h10"/>
      <path fill="currentColor" d="m4 12l4 3l-4 3z"/>
    </svg>
      {:else}<Icon name="list" size={sz} strokeWidth={2.2} />{/if}
    </button>
  {/if}

</div>

<style>
  .pc {
    display: flex;
    align-items: center;
    justify-content: center;
  }
  .pc-btn {
    background: none;
    border: none;
    color: inherit;
    cursor: pointer;
    padding: 0.25rem;
    border-radius: 50%;
    display: flex;
    align-items: center;
    justify-content: center;
    opacity: 0.8;
    transition: opacity var(--dur-fast), transform var(--dur-fast);
  }
  .pc-btn:hover:not(:disabled) { opacity: 1; transform: scale(1.1); }
  .pc-btn:active:not(:disabled) { transform: scale(0.95); }
  .pc-btn:disabled { opacity: 0.35; cursor: default; }
  .pc-btn.active { opacity: 1; color: var(--accent); }
  .pc-btn--play { padding: 0.3rem; }
  /* lyrics variant: disabled is visual only, never blocks clicks */
  .pc-disabled .pc-btn,
  .pc-disabled .ly-ctrl-btn,
  .pc-disabled .ly-play-btn {
    opacity: 0.38;
    cursor: default;
  }
  .pc-disabled .ly-ctrl-btn:hover,
  .pc-disabled .ly-play-btn:hover {
    color: rgba(255,255,255,0.5);
    background: none;
  }

  .am-play-row {
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 14px;
    width: 100%;
    padding: 4px 0;
  }

  .am-ctrl-btn {
    display: flex;
    align-items: center;
    justify-content: center;
    width: 54px;
    height: 54px;
    border-radius: 50%;
    border: none;
    background: none;
    color: rgba(255,255,255,0.5);
    cursor: pointer;
    transition: color var(--dur-fast), transform var(--dur-fast) var(--ease-spring);
    flex-shrink: 0;
  }

  .am-ctrl-btn:active {
    transform: scale(0.82);
  }

  .am-ctrl-btn:disabled,
  .am-play-btn:disabled {
    cursor: default;
    opacity: 0.35;
    transform: none;
  }

  .am-ctrl-btn.active {
    color: var(--accent, #fc3c44);
  }

  .ly-play-btn,
  .am-play-btn {
    position: relative;
    display: grid;
    place-items: center;
  }

  .ly-play-btn { width: 54px; height: 54px; border-radius: 50%; flex-shrink: 0; }

  .am-play-btn {
    width: 64px;
    height: 64px;
    border-radius: 50%;
    background: none;
    color: rgba(255,255,255,0.9);
    border: none;
    cursor: pointer;
    transition: color 0.15s, transform 0.15s cubic-bezier(.2,.9,.2,1);
    flex-shrink: 0;
  }

  .am-play-btn:active {
    transform: scale(0.85);
  }

  .am-play-btn:hover,
  .am-ctrl-btn:hover {
    color: #fff;
  }

  .am-icon {
    width: 32px;
    height: 32px;
    pointer-events: none;
  }

  .am-icon--play {
    width: 36px;
    height: 36px;
  }

  .play-glyph {
    grid-area: 1 / 1;
    display: grid;
    place-items: center;
    transition: opacity 160ms ease, transform 260ms cubic-bezier(.34, 1.56, .64, 1);
  }
  .play-glyph > .am-icon--play {
    grid-area: 1 / 1;
    transition: opacity 180ms var(--ease-out), transform 240ms cubic-bezier(.34, 1.56, .64, 1);
  }
  .am-pause-symbol, .playing .am-play-symbol { opacity: 0; transform: scale(.5) rotate(-60deg); }
  .playing .am-pause-symbol { opacity: 1; transform: none; }
  .is-loading .play-glyph { opacity: 0; transform: scale(.72); }
  .play-spinner {
    grid-area: 1 / 1;
    display: grid;
    place-items: center;
    opacity: 0;
    visibility: hidden;
    transform: scale(.55);
    pointer-events: none;
    transition: opacity 160ms ease, transform 280ms cubic-bezier(.34, 1.56, .64, 1), visibility .18s;
  }
  .is-loading .play-spinner { opacity: 1; visibility: visible; transform: none; }
  @media (prefers-reduced-motion: reduce) {
    .play-glyph, .play-glyph > .am-icon--play, .play-spinner { transition: none; }
  }

  .am-icon--fill {
    opacity: 0.95;
  }

  .am-icon--stroke {
    opacity: 0.92;
  }

</style>
