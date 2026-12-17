<script lang="ts">
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import Icon from './ui/Icon.svelte'

  let { menuOpen = false, queueOpen = false, onLyricSettings, onToggleQueue }: {
    menuOpen?: boolean
    queueOpen?: boolean
    onLyricSettings?: (anchor: HTMLElement) => void
    onToggleQueue?: () => void
  } = $props()
</script>

<div class="ly-dock" role="group" aria-label="歌词与队列">
  <button type="button" class="ly-dock-btn" class:active={playerPresentation.showTranslation}
    aria-pressed={playerPresentation.showTranslation} title="双语翻译 (T)" aria-label="双语翻译"
    onclick={() => { playerPresentation.showTranslation = !playerPresentation.showTranslation }}>译</button>
  <button type="button" class="ly-dock-btn" class:active={menuOpen}
    aria-pressed={menuOpen} title="歌词设置" aria-label="歌词设置"
    onclick={(event) => onLyricSettings?.(event.currentTarget)}>词</button>
  <span class="ly-dock-sep" aria-hidden="true"></span>
  <button type="button" class="ly-dock-btn ly-dock-queue" class:active={queueOpen}
    aria-pressed={queueOpen} title="待播队列" aria-label="待播队列" onclick={() => onToggleQueue?.()}>
    <Icon name="list" size={18} strokeWidth={2.4} />
  </button>
</div>

<style>
  .ly-dock {
    position: absolute;
    right: clamp(16px, calc(28px * var(--pc-scale, 1)), 36px);
    bottom: clamp(14px, calc(24px * var(--pc-scale, 1)), 30px);
    z-index: 36;
    display: flex;
    align-items: center;
    gap: 2px;
    padding: 4px;
    border: 1px solid var(--border, rgba(255, 255, 255, .1));
    border-radius: 999px;
    background: color-mix(in srgb, var(--bg-elevated, #242424) 78%, transparent);
    backdrop-filter: blur(24px) saturate(160%);
    -webkit-backdrop-filter: blur(24px) saturate(160%);
    box-shadow: 0 8px 24px rgba(0, 0, 0, .22);
    opacity: .6;
    animation: lyDockIn .42s cubic-bezier(.2, 0, 0, 1) backwards;
    transition: opacity .24s var(--ease-out, cubic-bezier(.2, .8, .2, 1)), background-color .24s ease, box-shadow .24s ease;
  }
  @keyframes lyDockIn {
    from { opacity: 0; translate: 0 10px; scale: .96; }
    to { opacity: .6; translate: 0 0; scale: 1; }
  }
  .ly-dock:hover,
  .ly-dock:focus-within {
    opacity: 1;
    background: color-mix(in srgb, var(--bg-elevated, #242424) 92%, transparent);
  }
  .ly-dock-btn {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    min-width: 38px;
    height: 38px;
    padding: 0 12px;
    border: 0;
    border-radius: 999px;
    background: transparent;
    color: var(--text-secondary, rgba(255, 255, 255, .65));
    font: inherit;
    font-size: 13px;
    font-weight: 500;
    line-height: 1;
    cursor: pointer;
    transition: background-color .2s var(--ease-out, cubic-bezier(.2, .8, .2, 1)), color .2s ease, scale .26s cubic-bezier(.22, .82, .28, 1.04);
  }
  .ly-dock-btn:hover { color: var(--text, #fff); }
  .ly-dock-btn:active { scale: .92; }
  .ly-dock-btn.active {
    background: var(--accent-bg, rgba(225, 59, 75, .16));
    color: var(--accent, #e13b4b);
  }
  .ly-dock-btn:focus-visible { outline: 2px solid var(--accent, #e13b4b); outline-offset: 2px; }
  .ly-dock-queue { width: 38px; padding: 0; }
  .ly-dock-sep { width: 1px; height: 14px; margin: 0 2px; background: var(--border, rgba(255, 255, 255, .12)); }
  @media (prefers-reduced-motion: reduce) {
    .ly-dock, .ly-dock-btn { animation: none; transition: none; }
  }
</style>
