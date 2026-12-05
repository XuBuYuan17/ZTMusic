<script lang="ts">
  import { mobileDrag } from '../app/mobile-interaction.ts';
  import { dialogFocus, desktopPanel, reducedMotion } from '../app/desktop-motion.ts';
  import { fade } from 'svelte/transition';
  import type { SongId } from '../types/music.ts';
  import { player } from '../stores/player.svelte.ts';
  import { QUALITY_ORDER } from '../utils/constants.ts';
  import { QUALITY_LABELS } from '../player/quality.ts';
  import SongContextStrip from './SongContextStrip.svelte';
  import { PLAYER_THEME_OPTIONS, type PlayerTheme } from '../stores/player-presentation.svelte.ts';
  import Icon from './ui/Icon.svelte';
  import NestedActionSheet from './NestedActionSheet.svelte';
  import LyricMatchPanel from './LyricMatchPanel.svelte';
  import type { useLyrics } from '../composables/useLyrics.svelte.ts';

  export type Panel = 'quality' | 'comments' | 'playlists' | 'songs' | 'theme' | 'lyrics';
  // 与 SongContextStrip 本地 ContextPanel 同型（该类型未导出）
  export type StripPanel = 'songs' | 'playlists' | 'comments';

  let {
    panel,
    nested = false,
    onClose,
    playerTheme,
    onSetPlayerTheme,
    onToggleTheme,
    onSetQuality,
    contextPanel = null,
    onContextPanelChange,
    onOpenArtist,
    lyricState = null,
    onToast,
  }: {
    panel: Panel | null
    nested?: boolean
    onClose?: () => void
    playerTheme: PlayerTheme
    onSetPlayerTheme: (theme: PlayerTheme) => void
    onToggleTheme?: () => void
    onSetQuality: (level: string) => void
    contextPanel?: StripPanel | null
    onContextPanelChange?: (panel: StripPanel | null) => void
    onOpenArtist?: (id: SongId) => void
    lyricState?: ReturnType<typeof useLyrics> | null
    onToast?: (message: string) => void
  } = $props();

  const qualityLabels: Record<string, string> = QUALITY_LABELS;

  let title = $derived.by(() => {
    if (panel === 'quality') return '音质';
    if (panel === 'comments') return '热评';
    if (panel === 'playlists') return '相似歌单';
    if (panel === 'songs') return '相似歌曲';
    if (panel === 'theme') return '播放器主题';
    if (panel === 'lyrics') return '歌词';
    return '';
  });

  let activeContextPanel = $derived.by<StripPanel | null>(() => {
    if (panel === 'comments') return contextPanel || 'comments';
    if (panel === 'playlists') return contextPanel || 'playlists';
    if (panel === 'songs') return contextPanel || 'songs';
    return null;
  });
</script>

{#if panel && nested}
  <NestedActionSheet {title} onBack={() => onClose?.()} fill={panel === 'comments' || panel === 'playlists' || panel === 'songs' || panel === 'lyrics'}>
    {@render content()}
  </NestedActionSheet>
{:else if panel}
  <div class="am-secondary-backdrop" transition:fade={{ duration: document.documentElement.classList.contains('mobile-runtime') && !reducedMotion() ? 240 : 0 }} role="presentation" onclick={() => onClose?.()}></div>
  <div class="am-secondary-sheet" data-bottom-panel in:desktopPanel out:desktopPanel use:dialogFocus={() => onClose?.()} tabindex="-1" role="dialog" aria-modal="true" class:compact={panel === 'quality' || panel === 'theme'} class:detail={panel === 'comments' || panel === 'playlists' || panel === 'songs'} aria-label={title}>
    <button class="m-sheet-handle" aria-label="关闭面板" onclick={() => onClose?.()} use:mobileDrag={{ close: () => onClose?.(), panel: true }}></button>
    <div class="am-secondary-header">
      <div class="am-secondary-title">{title}</div>
      <button class="am-secondary-close" type="button" aria-label="关闭" onclick={() => onClose?.()}>
        <Icon name="close" size={18} />
      </button>
    </div>
    {@render content()}
  </div>
{/if}

{#snippet content()}
    {#if panel === 'lyrics' && lyricState}
      <LyricMatchPanel {lyricState} {onToast} />
    {:else if panel === 'quality'}
      <div class="am-secondary-list">
        {#each QUALITY_ORDER as level}
          <button class="am-secondary-row" class:active={player.preferredLevel === level} aria-pressed={player.preferredLevel === level} type="button" onclick={() => onSetQuality(level)}>
            <Icon name={player.preferredLevel === level ? 'check' : 'music'} size={18} strokeWidth={1.8} />
            <span>{qualityLabels[level] || level}</span>
          </button>
        {/each}
      </div>
    {:else if panel === 'theme'}
      <div class="am-secondary-list">
        {#each PLAYER_THEME_OPTIONS as option (option.value)}
          <button class="am-secondary-row" class:active={playerTheme === option.value} aria-pressed={playerTheme === option.value} type="button" onclick={() => onSetPlayerTheme(option.value)}>
            <Icon name={playerTheme === option.value ? 'check' : option.icon} size={18} strokeWidth={1.8} />
            <span>{option.label}</span>
          </button>
        {/each}
        <button class="am-secondary-row" type="button" onclick={() => onToggleTheme?.()}>
          <Icon name="sun" size={18} strokeWidth={1.8} />
          <span>切换明暗色</span>
        </button>
      </div>
    {:else}
      <div class="am-secondary-context">
        <SongContextStrip variant="mobile" activePanel={activeContextPanel} showCards={false} onActivePanelChange={onContextPanelChange} onOpenArtist={onOpenArtist} />
      </div>
    {/if}
{/snippet}

<style>
  .am-secondary-backdrop {
    position: fixed;
    inset: 0;
    z-index: 44;
    background: transparent;
  }

  .am-secondary-sheet {
    position: fixed;
    left: 0;
    right: 0;
    bottom: 0;
    z-index: 45;
    width: 100%;
    max-height: min(68vh, 520px);
    display: flex;
    flex-direction: column;
    border: 1px solid var(--border);
    border-bottom: none;
    border-radius: var(--radius-lg) var(--radius-lg) 0 0;
    background: var(--bg-surface);
    box-shadow: 0 -8px 30px rgba(0,0,0,0.18);
    backdrop-filter: blur(40px) saturate(180%);
    -webkit-backdrop-filter: blur(40px) saturate(180%);
    overflow: hidden;
    animation: queue-slide-up 0.32s var(--ease-out);
  }

  .am-secondary-sheet.compact {
    height: auto;
  }

  .am-secondary-sheet.detail {
    height: min(68vh, 520px);
  }

  .am-secondary-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 18px 20px 14px;
    border-bottom: 1px solid var(--border);
  }

  .am-secondary-title {
    font-size: 18px;
    font-weight: 700;
    letter-spacing: 0;
  }

  .am-secondary-close {
    width: 32px;
    height: 32px;
    display: flex;
    align-items: center;
    justify-content: center;
    color: var(--text-tertiary);
    border-radius: 50%;
    transition: all 0.15s;
  }

  .am-secondary-close:active {
    background: rgba(255,255,255,0.1);
    color: #fff;
  }

  .am-secondary-list {
    flex: 0 1 auto;
    overflow-y: auto;
    padding: 8px 0 calc(12px + env(safe-area-inset-bottom));
  }

  .am-secondary-sheet.compact .am-secondary-list {
    padding-bottom: calc(16px + env(safe-area-inset-bottom));
  }

  .am-secondary-row {
    min-height: 44px;
    width: 100%;
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 20px;
    color: inherit;
    font-size: 14px;
    font-weight: 500;
    text-align: left;
    transition: background 0.1s;
  }

  .am-secondary-row:hover {
    background: var(--bg-hover);
  }

  .am-secondary-row.active {
    color: var(--accent);
    background: var(--accent-bg);
  }

  .am-secondary-row.active span {
    font-weight: 700;
  }

  .am-secondary-context {
    flex: 1;
    min-height: 0;
    overflow: hidden;
    padding: 0 0 calc(12px + env(safe-area-inset-bottom));
  }

  .am-secondary-context :global(.ly-context-detail) {
    position: static;
    width: 100%;
    height: 100%;
    max-height: none;
    margin: 0;
    padding: 0;
    border: 0;
    border-radius: 0;
    background: transparent;
    box-shadow: none;
    backdrop-filter: none;
    -webkit-backdrop-filter: none;
  }

  .am-secondary-context :global(.ly-context-detail-head) {
    display: none;
  }

  .am-secondary-context :global(.ly-context-tabs) {
    display: none;
  }

  .am-secondary-context :global(.ly-context-detail-body) {
    height: 100%;
    min-height: 0;
    overflow: hidden;
  }

  .am-secondary-context :global(.ly-context-comments) {
    height: 100%;
    min-height: 0;
    display: flex;
    flex-direction: column;
    gap: 0;
  }

  .am-secondary-context :global(.ly-context-detail-list),
  .am-secondary-context :global(.ly-context-comment-list),
  .am-secondary-context :global(.ly-context-detail-grid) {
    max-height: none;
    height: 100%;
    overflow-y: auto;
  }

  .am-secondary-context :global(.ly-context-comments .ly-context-comment-list) {
    flex: 1 1 auto;
    min-height: 0;
    height: auto;
    max-height: none;
  }

  .am-secondary-context :global(.ly-context-comment-form) {
    flex: 0 0 auto;
    gap: 7px;
    padding: 10px 16px 2px;
    border-top: 1px solid rgba(255,255,255,0.065);
    background: color-mix(in srgb, var(--bg-surface) 94%, transparent);
  }

  .am-secondary-context :global(.ly-context-comment-input) {
    min-height: 40px;
    max-height: 92px;
    padding: 9px 12px;
    border-radius: var(--radius-md);
    background: var(--bg-layer);
    font-size: 13px;
    line-height: 1.45;
  }

  .am-secondary-context :global(.ly-context-comment-foot) {
    min-height: 30px;
  }

  .am-secondary-context :global(.ly-context-comment-submit) {
    min-width: 64px;
    height: 30px;
  }

  .am-secondary-context :global(.ly-context-detail-grid) {
    display: flex;
    flex-direction: column;
    gap: 0;
    padding: 8px 0 18px;
  }

  .am-secondary-context :global(.ly-context-detail-playlist) {
    width: 100%;
    min-height: 64px;
    display: grid;
    grid-template-columns: 48px minmax(0, 1fr);
    align-items: center;
    gap: 12px;
    padding: 10px 20px;
    border-radius: 0;
    color: inherit;
    background: transparent;
    transition: background 0.1s;
  }

  .am-secondary-context :global(.ly-context-detail-playlist:hover),
  .am-secondary-context :global(.ly-context-detail-playlist:active) {
    background: var(--bg-hover);
  }

  .am-secondary-context :global(.ly-context-detail-playlist img),
  .am-secondary-context :global(.ly-context-detail-playlist .ly-context-cover-ph) {
    width: 48px;
    height: 48px;
    aspect-ratio: auto;
    margin: 0;
    border-radius: var(--radius-xs);
    object-fit: cover;
    background: var(--bg-layer);
    flex-shrink: 0;
  }

  .am-secondary-context :global(.ly-context-detail-playlist strong) {
    display: block;
    min-width: 0;
    color: rgba(255,255,255,0.9);
    font-size: 14px;
    line-height: 1.35;
    font-weight: 500;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .am-secondary-context :global(.ly-context-subhead) {
    display: flex;
    align-items: center;
    gap: 10px;
    min-height: 48px;
    padding: 6px 20px;
    border-bottom: 1px solid rgba(255,255,255,0.06);
  }

  .am-secondary-context :global(.ly-context-subhead button) {
    flex-shrink: 0;
    color: var(--accent);
    font-size: 14px;
    font-weight: 500;
  }

  .am-secondary-context :global(.ly-context-subhead span) {
    min-width: 0;
    color: rgba(255,255,255,0.9);
    font-size: 14px;
    font-weight: 500;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  /* 热评在手机上按“头像 / 用户信息 / 点赞 / 正文”组织，不再让每条评论像四个独立区块一样纵向摊开。 */
  .am-secondary-context :global(.ly-context-comment-list) {
    display: flex;
    flex-direction: column;
    gap: 0;
    padding: 4px 16px 18px;
    scroll-padding-top: 8px;
  }

  .am-secondary-context :global(.ly-context-comment-row) {
    /* Scroll the list, never shrink rows below their intrinsic content height. */
    flex: 0 0 auto;
    width: 100%;
    min-height: 0;
    display: grid;
    grid-template-columns: 38px minmax(0, 1fr);
    align-items: start;
    gap: 10px;
    padding: 14px 0 16px;
    border: 0;
    border-radius: 0;
    border-bottom: 1px solid var(--border);
    background: transparent;
  }

  .am-secondary-context :global(.ly-context-comment-row:last-child) {
    border-bottom: 0;
  }

  .am-secondary-context :global(.ly-context-comment-avatar) {
    width: 38px;
    height: 38px;
  }

  .am-secondary-context :global(.ly-context-comment-avatar img),
  .am-secondary-context :global(.ly-context-comment-avatar span) {
    width: 38px;
    height: 38px;
    display: grid;
    place-items: center;
    margin: 0;
    border-radius: 50%;
    object-fit: cover;
    overflow: hidden;
    background: var(--bg-layer);
    color: var(--text-tertiary);
    font-size: 13px;
    font-style: normal;
  }

  .am-secondary-context :global(.ly-context-comment-main) {
    min-width: 0;
  }

  .am-secondary-context :global(.ly-context-comment-heading) {
    min-width: 0;
    display: flex;
    align-items: flex-start;
    justify-content: space-between;
    gap: 10px;
  }

  .am-secondary-context :global(.ly-context-comment-meta) {
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .am-secondary-context :global(.ly-context-comment-meta strong) {
    min-width: 0;
    margin: 0;
    color: var(--text);
    font-size: 14px;
    line-height: 1.3;
    font-weight: 500;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .am-secondary-context :global(.ly-context-comment-meta small) {
    color: var(--text-tertiary);
    font-size: 11px;
    line-height: 1.3;
  }

  .am-secondary-context :global(.ly-context-comment-heading em) {
    flex: 0 0 auto;
    margin: 1px 0 0;
    color: var(--text-tertiary);
    font-size: 12px;
    line-height: 1.3;
    font-style: normal;
    white-space: nowrap;
  }

  .am-secondary-context :global(.ly-context-comment-main p) {
    min-width: 0;
    margin: 7px 0 0;
    padding: 0;
    color: var(--text-secondary);
    font-size: 14px;
    line-height: 1.55;
    overflow-wrap: anywhere;
    white-space: pre-wrap;
  }

  @media (max-width: 380px) {
    .am-secondary-context :global(.ly-context-comment-list) { padding-inline: 14px; }
    .am-secondary-context :global(.ly-context-comment-row) { grid-template-columns: 36px minmax(0, 1fr); gap: 9px; }
    .am-secondary-context :global(.ly-context-comment-avatar),
    .am-secondary-context :global(.ly-context-comment-avatar img),
    .am-secondary-context :global(.ly-context-comment-avatar span) { width: 36px; height: 36px; }
  }

  .am-secondary-context :global(.ly-context-comment-compose) {
    flex: 0 0 auto;
    width: calc(100% - 32px);
    min-height: 42px;
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 7px;
    margin: 8px 16px 2px;
    border: 1px solid var(--border);
    border-radius: var(--radius-md);
    color: var(--text-secondary);
    background: var(--bg-layer);
  }

  .am-secondary-context :global(.ly-context-comment-cancel) {
    color: var(--text-secondary);
    font-size: 13px;
  }

  @keyframes queue-slide-up {
    from { opacity: 0; transform: translateY(24px); }
    to { opacity: 1; transform: translateY(0); }
  }
</style>
