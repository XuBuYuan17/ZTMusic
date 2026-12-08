<script lang="ts">
  import { coverRectUrl } from '../utils/image.ts'
  import ProfileAvatar from './ui/ProfileAvatar.svelte'
  import IdentityBadge from './ui/IdentityBadge.svelte'
  import ConnectionChip from './ui/ConnectionChip.svelte'
  import StatGrid from './ui/StatGrid.svelte'
  import ProfileVisualSlot from './library/ProfileVisualSlot.svelte'
  import type { CardBackdropMode } from '../stores/card-backdrop.svelte.ts'

  let { profile, follow, fans, stats, connections = [], compact = false, backdropUrl = '', backdropHtml = '', visualMode = 'netease', active = true, playing = false, trackCover = '' }: {
    profile: { nickname: string; avatarUrl: string; backgroundUrl: string; identityLabel: string; signature: string; level: number | null }
    follow: string
    fans: string
    stats: { label: string; value: string }[]
    /** 已连接的音乐服务：点一下跳到音源设置 */
    connections?: { id: string; label: string; connected: boolean; onOpen?: () => void }[]
    /** 资料库首页用的紧凑版：头像更小、留白更少 */
    compact?: boolean
    /** 自定义背景图（本地图片），设置后不再用网易云背景 */
    backdropUrl?: string
    /** 自定义背景 HTML，设置后不再用网易云背景 */
    backdropHtml?: string
    visualMode?: CardBackdropMode
    active?: boolean
    playing?: boolean
    trackCover?: string
  } = $props()

  const backdrop = $derived(coverRectUrl(profile.backgroundUrl, 880, 520))
  const backdropImage = $derived(backdropUrl || backdrop)
  const hasVisual = $derived(visualMode === 'spectrum' || visualMode === 'ambient' || Boolean(backdropHtml || backdropImage))
</script>

<header class="account-card" class:account-card--compact={compact}>
  <div class="account-card__layout" class:has-visual={hasVisual}>
    {#if hasVisual}
      <div class="account-card__visual" aria-hidden="true">
        <ProfileVisualSlot mode={visualMode} image={backdropImage} html={backdropHtml} {active} {playing} cover={trackCover} />
      </div>
      <div class="account-card__scrim" aria-hidden="true"></div>
    {/if}
    <div class="account-card__content">
  <div class="account-card__identity">
    <ProfileAvatar class="account-card__avatar" source={profile.avatarUrl} />
    <div class="account-card__info">
      <div class="account-card__identity-line">
        <h1>{profile.nickname}</h1>
        {#if profile.level && profile.level > 0}<IdentityBadge class="account-card__level" kind="level" text={`Lv.${profile.level}`} />{/if}
        <IdentityBadge class="account-card__role" text={profile.identityLabel} />
        <span class="account-card__social"><span>关注 <strong>{follow}</strong></span><span>粉丝 <strong>{fans}</strong></span></span>
      </div>
      {#if profile.signature}<p class="account-card__signature">{profile.signature}</p>{/if}
      {#if connections.length}
        <div class="account-card__connections">
          {#each connections as connection (connection.id)}
            <ConnectionChip class="account-card__connection" service={connection.id} label={connection.label} connected={connection.connected} onOpen={connection.onOpen} />
          {/each}
        </div>
      {/if}

    </div>
  </div>

  <StatGrid class="account-card__stats" label="账号数据" {stats} />
    </div>
  </div>
</header>

<style>
  .account-card {
    container: account / inline-size;
    min-width: 0;
    width: 100%;
    border: 1px solid var(--border);
    border-radius: var(--radius-xl);
    overflow: hidden;
    background: var(--bg-surface);
  }
  .account-card__layout {
    position: relative; isolation: isolate; display: grid; min-width: 0;
  }
  .account-card__visual {
    position: absolute; inset: 0; z-index: 0; overflow: hidden; pointer-events: none;
  }
  .account-card__scrim {
    position: absolute; inset: 0; z-index: 1; pointer-events: none;
    background: linear-gradient(180deg,
      color-mix(in srgb, var(--bg-surface) 82%, transparent),
      color-mix(in srgb, var(--bg-surface) 92%, transparent));
  }
  .account-card__content {
    position: relative; z-index: 2; min-width: 0; display: grid;
    align-content: center; gap: var(--space-4); padding: var(--space-5);
  }
  .account-card__identity {
    --profile-avatar-size: 60px;
    display: grid; grid-template-columns: var(--profile-avatar-size) minmax(0, 1fr);
    align-items: start; gap: var(--space-3); min-width: 0;
  }
  .account-card__info { min-width: 0; }
  .account-card__identity-line { display: flex; flex-wrap: wrap; align-items: center; gap: 5px 7px; min-width: 0; }
  .account-card h1 {
    max-width: 100%; min-width: 0; margin: 0; color: var(--text);
    font-size: 19px; font-weight: 700; line-height: 1.25; overflow-wrap: anywhere;
  }
  .account-card__social {
    max-width: 100%; padding: 2px 7px; border-radius: 999px;
    background: var(--bg-layer); color: var(--text-secondary); font-size: 11px;
    border: 1px solid var(--border); overflow-wrap: anywhere;
  }
  .account-card__social { display: inline-flex; flex-wrap: wrap; gap: 4px 8px; font-variant-numeric: tabular-nums; }
  .account-card__social strong { color: var(--text); font-weight: 500; }
  .account-card__signature {
    display: -webkit-box; max-width: 56ch; margin: 5px 0 0; overflow: hidden;
    color: var(--text-secondary); font-size: 12px; line-height: 1.5; overflow-wrap: anywhere;
    -webkit-box-orient: vertical; -webkit-line-clamp: 2; line-clamp: 2;
  }
  .account-card__connections { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 7px; }
  .account-card__content :global(.account-card__stats) { padding-top: var(--space-3); border-top: 1px solid var(--border); }
  .account-card--compact .account-card__content { padding: var(--space-4); }

  /* One DOM; the container (not the OS or viewport) selects the layout. */
  @container account (min-width: 720px) {
    .account-card__layout.has-visual { grid-template-columns: minmax(0, 58fr) minmax(0, 42fr); min-height: 208px; }
    .has-visual .account-card__content { grid-area: 1 / 1; background: var(--bg-surface); }
    .has-visual .account-card__visual { position: relative; inset: auto; grid-area: 1 / 2; min-height: 100%; }
    .has-visual .account-card__scrim {
      grid-area: 1 / 2; background: linear-gradient(90deg, var(--bg-surface), transparent 45%);
    }
    .account-card__content, .account-card--compact .account-card__content { padding: var(--space-6); }
  }
  /* Narrow cards: one editorial surface, no nested pills or stat tiles. */
  @container account (max-width: 719px) {
    .account-card__content, .account-card--compact .account-card__content { padding: 14px; gap: 8px; }
    .account-card__scrim { background: color-mix(in srgb, var(--bg-surface) 94%, transparent); }
    .account-card__identity { --profile-avatar-size: 48px; align-items: center; gap: 4px 10px; }
    .account-card__info { display: contents; }
    .account-card__identity-line { grid-column: 2; gap: 3px 6px; }
    .account-card h1 { font-size: 18px; font-weight: 700; }
    .account-card__identity-line :global(.identity-badge) { padding: 0; border: 0; border-radius: 0; background: transparent; }
    .account-card__social { flex-basis: 100%; padding: 0; border: 0; background: transparent; font-size: 11px; gap: 10px; }
    .account-card__signature { grid-column: 1 / -1; margin: 4px 0 0; max-width: none; font-size: 12px; }
    .account-card__connections { grid-column: 1 / -1; margin: 0; gap: 4px 12px; }
    .account-card__connections :global(.connection-chip) { padding: 0 4px; border: 0; border-radius: var(--radius-xs); background: transparent; }
    .account-card__connections :global(button.connection-chip) { min-height: 44px; }
    .account-card__connections :global(button.connection-chip:hover) { background: var(--bg-hover); }
    .account-card__content :global(.account-card__stats) { gap: 0; padding-top: 10px; }
    .account-card__content :global(.account-card__stats > div) { padding: 0 4px; border: 0; border-radius: 0; background: transparent; text-align: center; gap: 2px; }
    .account-card__content :global(.account-card__stats dd) { font-size: 17px; font-weight: 700; }
  }
  @container account (max-width: 340px) {
    .account-card__content, .account-card--compact .account-card__content { padding: 12px; }
    .account-card__identity { --profile-avatar-size: 44px; }
    .account-card h1 { font-size: 16px; }
    .account-card__connections { gap: 4px 8px; }
  }
</style>
