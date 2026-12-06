<script lang="ts">
  import { coverRectUrl, coverUrl } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'

  let { profile, follow, fans, stats, connections = [], compact = false, backdropUrl = '', backdropHtml = '' }: {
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
  } = $props()

  const portrait = $derived(coverUrl(profile.avatarUrl, 192))
  const backdrop = $derived(coverRectUrl(profile.backgroundUrl, 880, 520))
  const backdropImage = $derived(backdropUrl || backdrop)
</script>

<header class="account-card" class:account-card--compact={compact} class:account-card--custom={Boolean(backdropUrl || backdropHtml)}>
  {#if backdropHtml}
    <iframe class="account-card__backdrop account-card__backdrop--frame" title="自定义背景" tabindex="-1" aria-hidden="true"
      sandbox="allow-scripts" srcdoc={backdropHtml}></iframe>
  {:else if backdropImage}
    {#key backdropImage}
      <img class="account-card__backdrop" src={backdropImage} alt="" decoding="async" referrerpolicy="no-referrer"
        onerror={(event) => event.currentTarget.setAttribute('hidden', '')} />
    {/key}
  {/if}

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
      </div>
      {#if profile.signature}<p class="account-card__signature">{profile.signature}</p>{/if}
      {#if connections.length}
        <div class="account-card__connections">
          {#each connections as connection (connection.id)}
            <button type="button" class="account-card__connection" onclick={() => connection.onOpen?.()}>
              <i class:off={!connection.connected} aria-hidden="true"></i>{connection.label} · {connection.connected ? '已连接' : '未连接'}
            </button>
          {/each}
        </div>
      {/if}
      <div class="account-card__social">
        <span>关注 <strong>{follow}</strong></span>
        <span>粉丝 <strong>{fans}</strong></span>
      </div>
    </div>
  </div>

  <dl class="account-card__stats" aria-label="账号数据">
    {#each stats as stat (stat.label)}
      <div><dt>{stat.label}</dt><dd>{stat.value}</dd></div>
    {/each}
  </dl>
</header>

<style>
  .account-card {
    --account-avatar-size: 88px;
    --account-backdrop-opacity: .42;
    container-type: inline-size;
    position: relative;
    isolation: isolate;
    display: grid;
    gap: 22px;
    min-width: 0;
    padding: clamp(16px, 3vw, 30px);
    border: 1px solid var(--border);
    border-radius: var(--radius-xl);
    background: var(--bg-surface);
  }

  :global(html[data-theme="dark"]) .account-card { --account-backdrop-opacity: .28; }

  /* 资料库首页的紧凑版：头像放大，行距与数据区收紧，整体比之前更矮 */
  .account-card--compact {
    --account-avatar-size: 96px;
    gap: 12px;
    padding: 14px 16px;
  }
  .account-card--compact .account-card__identity { gap: 18px; }
  .account-card--compact h1 { font-size: 21px; }
  .account-card--compact .account-card__signature { margin-top: 3px; font-size: 13px; line-height: 1.5; }
  .account-card--compact .account-card__connections { margin-top: 7px; }
  .account-card--compact .account-card__connection { min-height: 26px; }
  .account-card--compact .account-card__social { margin-top: 6px; font-size: 11.5px; }
  .account-card--compact .account-card__stats { padding-top: 9px; gap: 3px; }
  .account-card--compact .account-card__stats dt { font-size: 11px; }
  .account-card--compact .account-card__stats dd { font-size: 17px; }

  .account-card__backdrop {
    position: absolute;
    z-index: -1;
    inset: 0 0 auto auto;
    width: 57%;
    height: 82%;
    border-radius: 0 var(--radius-xl) 0 0;
    object-fit: cover;
    object-position: right center;
    opacity: var(--account-backdrop-opacity);
    pointer-events: none;
    mask-image: linear-gradient(to right, transparent, #000 78%), linear-gradient(to bottom, #000 48%, transparent);
    mask-composite: intersect;
  }

  /* 自定义 HTML 用沙箱 iframe 承载：没有 allow-same-origin，拿不到父页面和本地存储 */
  .account-card__backdrop--frame { border: 0; background: transparent; color-scheme: normal; }

  /* 自定义背景（图片 / HTML）铺满整张卡，靠一层 scrim 保住文字对比度 */
  .account-card--custom .account-card__backdrop {
    inset: 0;
    width: 100%;
    height: 100%;
    border-radius: inherit;
    object-position: center;
    opacity: 1;
    mask-image: none;
  }

  .account-card--custom::after {
    content: '';
    position: absolute;
    inset: 0;
    z-index: -1;
    border-radius: inherit;
    background:
      linear-gradient(to bottom, transparent 46%, color-mix(in srgb, var(--bg-surface) 62%, transparent)),
      linear-gradient(100deg,
        color-mix(in srgb, var(--bg-surface) 90%, transparent) 4%,
        color-mix(in srgb, var(--bg-surface) 54%, transparent) 48%,
        color-mix(in srgb, var(--bg-surface) 30%, transparent));
    pointer-events: none;
  }

  .account-card__identity {
    position: relative;
    display: grid;
    grid-template-columns: var(--account-avatar-size) minmax(0, 1fr);
    align-items: center;
    gap: 20px;
    min-width: 0;
  }

  .account-card__avatar {
    position: relative;
    display: grid;
    place-items: center;
    width: var(--account-avatar-size);
    height: var(--account-avatar-size);
    overflow: hidden;
    border-radius: 50%;
    background: var(--bg-elevated);
    color: var(--text-secondary);
  }

  .account-card__avatar img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
  .account-card__info { min-width: 0; }
  .account-card__identity-line { display: flex; flex-wrap: wrap; align-items: center; gap: 5px 9px; min-width: 0; }

  .account-card h1 {
    max-width: 100%;
    min-width: 0;
    margin: 0;
    color: var(--text);
    font-size: 28px;
    font-weight: 700;
    line-height: 1.2;
    overflow-wrap: anywhere;
  }

  .account-card__level {
    padding: 3px 7px;
    border-radius: 999px;
    background: var(--accent-bg);
    color: var(--accent);
    font-size: 11px;
    font-weight: 700;
    white-space: nowrap;
  }

  .account-card__role { max-width: 100%; color: var(--text-secondary); font-size: 12px; overflow-wrap: anywhere; }

  .account-card__signature {
    display: -webkit-box;
    max-width: 56ch;
    margin: 8px 0 0;
    overflow: hidden;
    color: var(--text-secondary);
    font-size: 14px;
    line-height: 1.55;
    overflow-wrap: anywhere;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 2;
    line-clamp: 2;
  }

  .account-card__connections { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 12px; }
  .account-card__connection { display: inline-flex; align-items: center; gap: 6px; min-height: 28px; padding: 0 11px; border: 1px solid var(--border); border-radius: 999px; background: color-mix(in srgb, var(--bg-surface) 70%, transparent); color: var(--text-secondary); font-size: 12px; cursor: pointer; }
  .account-card__connection:hover { border-color: color-mix(in srgb, var(--text) 24%, var(--border)); color: var(--text); }
  .account-card__connection i { width: 6px; height: 6px; border-radius: 50%; background: #3ecf8e; }
  .account-card__connection i.off { background: var(--text-tertiary); }

  .account-card__social { display: flex; flex-wrap: wrap; gap: 5px 18px; margin-top: 10px; color: var(--text-secondary); font-size: 12px; }
  .account-card__social strong { margin-inline-start: 3px; color: var(--text); font-weight: 500; }

  .account-card__stats {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 8px;
    margin: 0;
    padding: 15px 0 0;
    border-top: 1px solid var(--border);
  }

  .account-card__stats > div { display: flex; flex-direction: column; gap: 4px; min-width: 0; }
  .account-card__stats dt { color: var(--text-secondary); font-size: 12px; overflow-wrap: anywhere; }
  .account-card__stats dd { order: -1; margin: 0; color: var(--text); font-size: 24px; line-height: 1.2; font-weight: 700; font-variant-numeric: tabular-nums; }

  /* 窄容器（手机）：头像与文字并排，签名限一行，关注/粉丝收起，整体压到 ~170px 高。
     注意 container-type 在卡片自身上，所以卡片自己的 padding/gap 只能走媒体查询。 */
  @media (max-width: 480px) {
    .account-card {
      gap: 10px;
      padding: 12px 14px;
      border-radius: var(--radius-lg);
    }
  }

  @container (max-width: 480px) {
    .account-card__identity {
      --account-avatar-size: 56px;
      grid-template-columns: var(--account-avatar-size) minmax(0, 1fr);
      gap: 10px;
      align-items: center;
    }

    .account-card h1 { font-size: 17px; line-height: 1.25; }
    .account-card__level { padding: 1px 6px; font-size: 10px; }
    .account-card__role { font-size: 11px; }
    .account-card__signature { margin-top: 3px; font-size: 12px; line-height: 1.45; -webkit-line-clamp: 1; line-clamp: 1; }
    .account-card__connections { margin-top: 6px; gap: 6px; }
    .account-card__connection { min-height: 22px; padding: 0 8px; gap: 5px; font-size: 11px; }
    .account-card__social { display: none; }
    .account-card__stats { padding-top: 8px; gap: 4px; }
    .account-card__stats dt { font-size: 11px; }
    .account-card__stats dd { font-size: 16px; }
  }
</style>
