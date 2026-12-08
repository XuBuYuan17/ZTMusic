<script lang="ts">
  import { coverRectUrl, coverUrl } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'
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

  const portrait = $derived(coverUrl(profile.avatarUrl, 192))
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
    <span class="account-card__avatar" aria-hidden="true">
      <Icon name="user" size={28} />
      {#if portrait}
        {#key portrait}
          <img src={portrait} alt="" decoding="async" referrerpolicy="no-referrer"
            onerror={(event) => event.currentTarget.setAttribute('hidden', '')} />
        {/key}
      {/if}
    </span>
    <div class="account-card__info">
      <div class="account-card__identity-line">
        <h1>{profile.nickname}</h1>
        {#if profile.level && profile.level > 0}<span class="account-card__level">Lv.{profile.level}</span>{/if}
        {#if profile.identityLabel}<span class="account-card__role">{profile.identityLabel}</span>{/if}
        <span class="account-card__social"><span>关注 <strong>{follow}</strong></span><span>粉丝 <strong>{fans}</strong></span></span>
      </div>
      {#if profile.signature}<p class="account-card__signature">{profile.signature}</p>{/if}
      {#if connections.length}
        <div class="account-card__connections">
          {#each connections as connection (connection.id)}
            <button type="button" class="account-card__connection" class:connected={connection.connected} data-service={connection.id} onclick={() => connection.onOpen?.()}>
              <i class:off={!connection.connected} aria-hidden="true"></i>{connection.label} · {connection.connected ? '已连接' : '未连接'}
            </button>
          {/each}
        </div>
      {/if}

    </div>
  </div>

  <dl class="account-card__stats" aria-label="账号数据">
    {#each stats as stat (stat.label)}
      <div><dt>{stat.label}</dt><dd>{stat.value}</dd></div>
    {/each}
  </dl>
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
      color-mix(in srgb, var(--bg-surface) 86%, transparent),
      color-mix(in srgb, var(--bg-surface) 96%, transparent));
  }
  .account-card__content {
    position: relative; z-index: 2; min-width: 0; display: grid;
    align-content: center; gap: var(--space-4); padding: var(--space-5);
  }
  .account-card__identity {
    display: grid; grid-template-columns: 60px minmax(0, 1fr);
    align-items: start; gap: var(--space-3); min-width: 0;
  }
  .account-card__avatar {
    position: relative; display: grid; place-items: center;
    width: 60px; aspect-ratio: 1; overflow: hidden; border-radius: 50%;
    border: 1px solid var(--border); background: var(--bg-elevated); color: var(--text-secondary);
  }
  .account-card__avatar img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
  .account-card__info { min-width: 0; }
  .account-card__identity-line { display: flex; flex-wrap: wrap; align-items: center; gap: 5px 7px; min-width: 0; }
  .account-card h1 {
    max-width: 100%; min-width: 0; margin: 0; color: var(--text);
    font-size: 19px; font-weight: 700; line-height: 1.25; overflow-wrap: anywhere;
  }
  .account-card__level, .account-card__role, .account-card__social {
    max-width: 100%; padding: 2px 7px; border-radius: 999px;
    background: var(--bg-layer); color: var(--text-secondary); font-size: 11px;
    border: 1px solid var(--border); overflow-wrap: anywhere;
  }
  .account-card__level { background: var(--accent-bg); color: var(--accent); font-weight: 700; white-space: nowrap; }
  .account-card__social { display: inline-flex; flex-wrap: wrap; gap: 4px 8px; font-variant-numeric: tabular-nums; }
  .account-card__social strong { color: var(--text); font-weight: 500; }
  .account-card__signature {
    display: -webkit-box; max-width: 56ch; margin: 5px 0 0; overflow: hidden;
    color: var(--text-secondary); font-size: 12px; line-height: 1.5; overflow-wrap: anywhere;
    -webkit-box-orient: vertical; -webkit-line-clamp: 2; line-clamp: 2;
  }
  .account-card__connections { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 7px; }
  .account-card__connection {
    display: inline-flex; align-items: center; gap: 6px; min-height: 28px;
    max-width: 100%; padding: 2px 9px; border: 1px solid var(--border); border-radius: 999px;
    background: var(--bg-layer); color: var(--text-secondary); font-size: 11px; text-align: left;
  }
  .account-card__connection.connected { background: color-mix(in srgb, var(--service-color, #22a36b) 12%, var(--bg-surface)); }
  .account-card__connection[data-service="bilibili"] { --service-color: #e46c9c; }
  .account-card__connection i { flex: none; width: 6px; height: 6px; border-radius: 50%; background: var(--service-color, #22a36b); }
  .account-card__connection i.off { background: var(--text-tertiary); }
  .account-card__connection:hover { border-color: var(--border-strong); color: var(--text); }
  .account-card__connection:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .account-card__stats {
    display: grid; grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: var(--space-2); margin: 0; padding: var(--space-3) 0 0; border-top: 1px solid var(--border);
  }
  .account-card__stats > div {
    display: flex; flex-direction: column; gap: 3px; min-width: 0; padding: 10px;
    border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-layer);
  }
  .account-card__stats dt { color: var(--text-secondary); font-size: 11px; overflow-wrap: anywhere; }
  .account-card__stats dd {
    order: -1; margin: 0; color: var(--text); font-size: 17px; line-height: 1.25;
    font-weight: 700; font-variant-numeric: tabular-nums; overflow-wrap: anywhere;
  }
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
  @container account (max-width: 480px) {
    .account-card__content, .account-card--compact .account-card__content { padding: var(--space-3); gap: var(--space-3); }
    .account-card__identity { grid-template-columns: 52px minmax(0, 1fr); gap: var(--space-2); }
    .account-card__avatar { width: 52px; }
    .account-card h1 { font-size: 17px; }
    .account-card__stats > div { padding: 8px; }
    .account-card__stats dd { font-size: 16px; }
  }
  @media (pointer: coarse) {
    .account-card__connection { min-height: 44px; }
  }
</style>
