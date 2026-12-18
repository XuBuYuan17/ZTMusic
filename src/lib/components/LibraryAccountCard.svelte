<script lang="ts">
  import ProfileAvatar from './ui/ProfileAvatar.svelte'
  import IdentityBadge from './ui/IdentityBadge.svelte'
  import ConnectionChip from './ui/ConnectionChip.svelte'
  import StatGrid from './ui/StatGrid.svelte'
  import Icon from './ui/Icon.svelte'

  let { profile, follow, fans, stats, connections = [], compact = false, plain = false, onOpenIdentity, onSearch }: {
    profile: { nickname: string; avatarUrl: string; identityLabel: string; signature: string; level: number | null }
    follow: string
    fans: string
    stats: { label: string; value: string }[]
    /** 已连接的音乐服务：点一下跳到音源设置 */
    connections?: { id: string; label: string; connected: boolean; onOpen?: () => void }[]
    /** 资料库首页用的紧凑版：头像更小、留白更少 */
    compact?: boolean
    /** 导航面板里只保留资料内容，不渲染卡片容器 */
    plain?: boolean
    onOpenIdentity?: () => void
    /** 移动端卡片里的快捷搜索入口 */
    onSearch?: () => void
  } = $props()
</script>

<header class="account-card" class:account-card--compact={compact} class:account-card--plain={plain}>
  <div class="account-card__layout">
    <div class="account-card__content">
      <div class="account-card__identity">
        <ProfileAvatar class="account-card__avatar" source={profile.avatarUrl} />
        <div class="account-card__info">
          <div class="account-card__identity-line">
            {#if onOpenIdentity}
              <button type="button" class="account-card__name" onclick={onOpenIdentity} aria-label={`账号设置：${profile.nickname}`}>{profile.nickname}</button>
            {:else}
              <h1>{profile.nickname}</h1>
            {/if}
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
        {#if onSearch}
          <button type="button" class="account-card__search" aria-label="全局搜索" title="搜索曲目、歌手或歌单" onclick={onSearch}>
            <Icon name="search" size={18} />
          </button>
        {/if}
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
    background: linear-gradient(180deg, color-mix(in srgb, var(--text) 2%, var(--bg-surface)), var(--bg-surface));
    box-shadow: var(--card-highlight);
  }
  .account-card__layout {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    min-width: 0;
  }
  .account-card__content {
    min-width: 0;
    display: block;
    padding: 12px;
  }
  .account-card__identity {
    --profile-avatar-size: 44px;
    display: grid;
    grid-template-columns: var(--profile-avatar-size) minmax(0, 1fr) auto;
    align-items: center;
    column-gap: 10px;
    row-gap: 10px;
    min-width: 0;
  }
  .account-card__identity > :global(.account-card__avatar) { grid-column: 1; grid-row: 1; align-self: center; }
  .account-card__info { display: contents; }
  .account-card__identity-line {
    grid-column: 2;
    grid-row: 1;
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 3px 6px;
    min-width: 0;
  }
  .account-card h1, .account-card__name {
    max-width: 100%;
    min-width: 0;
    margin: 0;
    color: var(--text);
    font-size: 16px;
    font-weight: 700;
    line-height: 1.25;
    overflow-wrap: anywhere;
  }
  .account-card__name { padding: 0; border: 0; background: transparent; text-align: start; cursor: pointer; }
  .account-card__name:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; border-radius: var(--radius-xs); }
  .account-card__identity-line :global(.identity-badge) { padding: 0 4px; border: 0; border-radius: var(--radius-xs); background: transparent; font-size: 11px; }
  .account-card__social {
    display: inline-flex;
    flex-wrap: wrap;
    gap: 4px 8px;
    padding: 0;
    border: 0;
    background: transparent;
    color: var(--text-tertiary);
    font-size: 11px;
    font-variant-numeric: tabular-nums;
  }
  .account-card__social strong { color: var(--text-secondary); font-weight: 500; }
  .account-card__signature {
    display: none;
    max-width: 56ch;
    margin: 4px 0 0;
    overflow: hidden;
    color: var(--text-secondary);
    font-size: 12px;
    line-height: 1.5;
    overflow-wrap: anywhere;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 1;
    line-clamp: 1;
  }
  .account-card__connections {
    grid-column: 1 / -1;
    grid-row: 2;
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    min-width: 0;
    margin: 0;
    padding-top: 10px;
    border-top: 1px solid var(--border);
  }
  .account-card__connections :global(.connection-chip) { padding: 0 8px; border: 0; border-radius: var(--radius-xs); background: transparent; }
  .account-card__connections :global(button.connection-chip) { min-height: 32px; }
  .account-card__connections :global(button.connection-chip:hover) { background: var(--bg-hover); }
  .account-card__search {
    grid-column: 3;
    grid-row: 1;
    display: grid;
    place-items: center;
    width: 38px;
    height: 38px;
    padding: 0;
    border: 1px solid var(--border);
    border-radius: var(--radius-md);
    background: color-mix(in srgb, var(--text) 5%, transparent);
    color: var(--text-secondary);
    cursor: pointer;
  }
  .account-card__search:hover { color: var(--text); background: var(--bg-hover); }
  .account-card__search:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .account-card__content :global(.account-card__stats) {
    display: none;
    grid-column: 2;
    gap: 0;
    padding: 13px 4px;
    border: 1px solid var(--border);
    border-radius: var(--radius-lg);
    background:
      linear-gradient(135deg, color-mix(in srgb, var(--accent) 7%, transparent), transparent 44%),
      color-mix(in srgb, var(--bg-surface) 74%, transparent);
    backdrop-filter: blur(18px) saturate(135%);
    -webkit-backdrop-filter: blur(18px) saturate(135%);
    box-shadow: var(--card-highlight), 0 6px 20px rgb(0 0 0 / .04);
  }
  .account-card__content :global(.account-card__stats > div) {
    padding: 1px 14px;
    border: 0;
    border-radius: 0;
    background: transparent;
    gap: 4px;
  }
  .account-card__content :global(.account-card__stats > div + div) { border-left: 1px solid var(--border); }
  .account-card__content :global(.account-card__stats dt) {
    display: inline-flex;
    align-items: center;
    color: var(--text-secondary);
    font-size: 10.5px;
    white-space: nowrap;
  }
  .account-card__content :global(.account-card__stats dt svg) { color: color-mix(in srgb, var(--accent) 78%, var(--text-secondary)); }
  .account-card__content :global(.account-card__stats dd) {
    color: var(--text);
    font-size: 23px;
    line-height: 1.08;
    font-weight: 700;
    letter-spacing: -0.01em;
  }

  /* 宽卡片：左侧身份栏 + 右侧毛玻璃数据胶囊 */
  @container account (min-width: 720px) {
    .account-card__layout { min-height: 132px; }
    .account-card__content {
      display: grid;
      grid-template-columns: minmax(0, 58fr) minmax(0, 42fr);
      align-items: center;
      gap: var(--space-5);
      padding: var(--space-4) var(--space-5);
    }
    .account-card__identity {
      --profile-avatar-size: 52px;
      grid-template-columns: var(--profile-avatar-size) minmax(0, 1fr);
      align-items: start;
      gap: var(--space-3);
      padding-left: 4px;
    }
    .account-card__info { display: block; }
    .account-card__identity-line { gap: 5px 7px; }
    .account-card h1, .account-card__name { font-size: 18px; }
    .account-card__identity-line :global(.identity-badge) { padding: 2px 7px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-layer); font-size: 11px; }
    .account-card__identity-line :global(.identity-badge.level) { border-color: transparent; background: var(--accent-bg); color: var(--accent); }
    .account-card__social { padding: 2px 7px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-layer); color: var(--text-secondary); gap: 4px 8px; }
    .account-card__social strong { color: var(--text); }
    .account-card__signature { display: -webkit-box; }
    .account-card__connections { grid-column: auto; grid-row: auto; margin-top: 8px; padding-top: 0; border-top: 0; gap: 6px; }
    .account-card__connections :global(.connection-chip) { padding: 2px 9px; border: 1px solid var(--border); border-radius: 999px; }
    .account-card__search { display: none; }
    .account-card__content :global(.account-card__stats) { display: grid; }
  }

  @container account (max-width: 340px) {
    .account-card__content { padding: 10px; }
    .account-card__identity { --profile-avatar-size: 40px; column-gap: 8px; }
    .account-card h1, .account-card__name { font-size: 15px; }
    .account-card__connections { gap: 4px 8px; padding-top: 8px; }
  }

  .account-card--plain { border: 0; border-radius: 0; background: transparent; box-shadow: none; overflow: visible; }
  .account-card--plain .account-card__content { padding: 0; }
  .account-card--plain .account-card__content :global(.account-card__stats) { display: none; }
  .account-card--plain .account-card__connections { padding-top: 8px; }
</style>
