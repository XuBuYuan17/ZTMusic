<script lang="ts">
  import { coverRectUrl, coverUrl } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'

  let { profile, follow, fans, stats }: {
    profile: { nickname: string; avatarUrl: string; backgroundUrl: string; identityLabel: string; signature: string; level: number | null }
    follow: string
    fans: string
    stats: { label: string; value: string }[]
  } = $props()

  const portrait = $derived(coverUrl(profile.avatarUrl, 192))
  const backdrop = $derived(coverRectUrl(profile.backgroundUrl, 880, 520))
</script>

<header class="account-card">
  {#if backdrop}
    {#key backdrop}
      <img class="account-card__backdrop" src={backdrop} alt="" decoding="async" referrerpolicy="no-referrer"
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

  @container (max-width: 480px) {
    .account-card__identity {
      --account-avatar-size: 60px;
      grid-template-columns: minmax(0, 1fr);
      gap: 11px;
    }

    .account-card h1 { font-size: 23px; }
    .account-card__signature { margin-top: 6px; font-size: 13px; }
    .account-card__social { margin-top: 8px; }
    .account-card__stats { padding-top: 12px; }
    .account-card__stats dd { font-size: 21px; }
  }
</style>
