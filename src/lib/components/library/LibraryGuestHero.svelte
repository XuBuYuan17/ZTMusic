<script lang="ts">
  import Icon from '../ui/Icon.svelte'
  import IdentityBadge from '../ui/IdentityBadge.svelte'
  import ProfileAvatar from '../ui/ProfileAvatar.svelte'
  import type { BiliProfile } from '../../player/bilibili-library.ts'

  let {
    biliOnly = false,
    biliProfile = null,
    biliAvailable = false,
    biliConnected = false,
    following = undefined,
    fans = undefined,
    folders = undefined,
    onOpenLogin,
    onOpenSources,
  }: {
    biliOnly?: boolean
    biliProfile?: BiliProfile | null
    biliAvailable?: boolean
    biliConnected?: boolean
    following?: string
    fans?: string
    folders?: string
    onOpenLogin?: () => void
    onOpenSources?: () => void
  } = $props()
</script>

<section class="library-welcome" class:library-welcome--bili={biliOnly} aria-label={biliOnly ? 'B 站账号' : '网易云登录'}>
  <span class="library-welcome__aura library-welcome__aura--left" aria-hidden="true"></span>
  <span class="library-welcome__aura library-welcome__aura--right" aria-hidden="true"></span>

  <div class="library-welcome__content">
    {#if biliOnly && biliProfile}
      <div class="library-welcome__main">
        <div class="library-welcome__avatar-wrap">
          <span class="library-welcome__avatar-glow" aria-hidden="true"></span>
          <ProfileAvatar class="library-welcome__avatar" source={biliProfile.avatarUrl} iconSize={36} />
        </div>
        <div class="library-welcome__copy">
          <div class="library-welcome__eyebrow">
            <span class="library-welcome__dot" aria-hidden="true"></span>
            <span>B 站账号</span>
          </div>
          <div class="library-welcome__name-line">
            <h2>{biliProfile.name}</h2>
            {#if biliProfile.level && biliProfile.level > 0}
              <IdentityBadge class="library-welcome__level" kind="level" text={`Lv.${biliProfile.level}`} />
            {/if}
            <IdentityBadge class="library-welcome__role" text="B站" />
          </div>
          <span class="library-welcome__social">
            关注 <strong>{following || '—'}</strong> · 粉丝 <strong>{fans || '—'}</strong>
            {#if biliConnected && folders} · 收藏夹 <strong>{folders}</strong>{/if}
          </span>
          {#if biliProfile.signature}
            <p class="library-welcome__bio">{biliProfile.signature}</p>
          {/if}
        </div>
      </div>
      <div class="library-welcome__actions">
        <button type="button" class="library-welcome__bili-btn" onclick={onOpenSources}>管理 B 站账号</button>
        {#if onOpenLogin}
          <button type="button" class="library-welcome__ghost" onclick={onOpenLogin}>登录网易云</button>
        {/if}
      </div>
    {:else}
      <div class="library-welcome__main">
        <div class="library-welcome__mark-wrap" aria-hidden="true">
          <span class="library-welcome__mark-glow"></span>
          <span class="library-welcome__mark"><Icon name="music" size={32} /></span>
        </div>
        <div class="library-welcome__copy">
          <div class="library-welcome__eyebrow">
            <span class="library-welcome__dot" aria-hidden="true"></span>
            <span>网易云音乐</span>
          </div>
          <h2>登录后同步你的歌单</h2>
          <p class="library-welcome__meta">歌单、「我喜欢的音乐」和云盘，登录一次就都在这里</p>
          <div class="library-welcome__perks" aria-label="登录后可同步">
            <span class="library-welcome__perk"><Icon name="library" size={13} />歌单</span>
            <span class="library-welcome__perk"><Icon name="heart" size={13} />我喜欢的音乐</span>
            <span class="library-welcome__perk"><Icon name="cloud" size={13} />云盘</span>
          </div>
        </div>
      </div>
      <div class="library-welcome__actions">
        <button type="button" class="library-login-btn library-welcome__primary" onclick={onOpenLogin}>登录网易云</button>
        {#if biliAvailable}
          <button type="button" class="library-welcome__ghost" onclick={onOpenSources}>
            {biliConnected ? '管理 B 站账号' : '连接 B 站'}
          </button>
        {/if}
      </div>
    {/if}
  </div>
</section>

<style>
  .library-welcome {
    --welcome-accent: var(--accent);
    --welcome-accent-soft: rgba(255, 59, 48, .16);
    --welcome-accent-border: rgba(255, 59, 48, .34);
    --welcome-aura-1: rgba(255, 72, 88, .26);
    --welcome-aura-2: rgba(251, 114, 153, .18);
    --welcome-pill: rgba(255, 255, 255, .045);
    --welcome-pill-border: rgba(255, 255, 255, .08);
    --welcome-ghost-bg: rgba(255, 255, 255, .05);
    --welcome-ghost-border: rgba(255, 255, 255, .14);
    --welcome-ghost-hover: rgba(255, 255, 255, .09);
    position: relative;
    isolation: isolate;
    min-width: 0;
    width: 100%;
    border: 1px solid rgba(255, 255, 255, .10);
    border-radius: var(--radius-xl);
    overflow: hidden;
    background: rgba(22, 22, 27, .78);
    -webkit-backdrop-filter: blur(24px) saturate(165%);
    backdrop-filter: blur(24px) saturate(165%);
    box-shadow: inset 0 1px 0 rgba(255, 255, 255, .08), 0 18px 44px rgba(0, 0, 0, .22);
  }
  .library-welcome--bili {
    --welcome-accent: #fb7299;
    --welcome-accent-soft: rgba(251, 114, 153, .16);
    --welcome-accent-border: rgba(251, 114, 153, .36);
    --welcome-aura-1: rgba(251, 114, 153, .32);
    --welcome-aura-2: rgba(108, 180, 238, .24);
  }
  :global([data-theme="light"]) .library-welcome {
    --welcome-accent-soft: rgba(230, 0, 18, .10);
    --welcome-accent-border: rgba(230, 0, 18, .28);
    --welcome-aura-1: rgba(255, 72, 88, .16);
    --welcome-aura-2: rgba(251, 114, 153, .14);
    --welcome-pill: rgba(15, 18, 25, .045);
    --welcome-pill-border: rgba(15, 18, 25, .075);
    --welcome-ghost-bg: rgba(15, 18, 25, .035);
    --welcome-ghost-border: rgba(15, 18, 25, .12);
    --welcome-ghost-hover: rgba(15, 18, 25, .075);
    border-color: rgba(15, 18, 25, .09);
    background: rgba(246, 248, 252, .76);
    box-shadow: inset 0 1px 0 rgba(255, 255, 255, .62), 0 18px 40px rgba(15, 18, 28, .09);
  }
  :global([data-theme="light"]) .library-welcome--bili {
    --welcome-accent-soft: rgba(251, 114, 153, .14);
    --welcome-accent-border: rgba(251, 114, 153, .34);
    --welcome-aura-1: rgba(251, 114, 153, .20);
    --welcome-aura-2: rgba(108, 180, 238, .16);
  }
  :global(html.mobile-runtime) .library-welcome { background: var(--md-container, #1c1c1e); -webkit-backdrop-filter: none; backdrop-filter: none; }
  :global(html.mobile-runtime) .library-welcome__aura,
  :global(html.mobile-runtime) .library-welcome__mark-glow,
  :global(html.mobile-runtime) .library-welcome__avatar-glow { display: none; }
  .library-welcome__aura { position: absolute; z-index: 0; border-radius: 50%; filter: blur(46px); pointer-events: none; }
  .library-welcome__aura--left { top: -92px; left: -52px; width: 280px; height: 220px; background: var(--welcome-aura-1); }
  .library-welcome__aura--right { right: 4%; bottom: -104px; width: 260px; height: 200px; background: var(--welcome-aura-2); }
  .library-welcome__content { position: relative; z-index: 1; min-width: 0; display: flex; flex-direction: column; gap: 14px; padding: 16px; }
  .library-welcome__main { min-width: 0; display: flex; align-items: center; gap: 13px; }
  .library-welcome__mark-wrap { position: relative; flex: none; width: 64px; height: 64px; }
  .library-welcome__avatar-wrap { --profile-avatar-size: 64px; position: relative; flex: none; width: var(--profile-avatar-size); height: var(--profile-avatar-size); }
  .library-welcome__mark-glow, .library-welcome__avatar-glow { position: absolute; z-index: 0; inset: -4px; border-radius: var(--radius-lg); background: var(--welcome-aura-1); filter: blur(12px); opacity: .85; pointer-events: none; }
  .library-welcome__mark { position: relative; z-index: 1; width: 100%; height: 100%; display: grid; place-items: center; overflow: hidden; border: 1px solid rgba(255, 255, 255, .12); border-radius: var(--radius-lg); background: linear-gradient(145deg, rgba(255, 72, 88, .38), rgba(255, 255, 255, .06)); box-shadow: 0 10px 24px rgba(0, 0, 0, .24), inset 0 1px 0 rgba(255, 255, 255, .14); color: #fff; }
  .library-welcome--bili .library-welcome__mark { background: linear-gradient(145deg, rgba(251, 114, 153, .42), rgba(108, 180, 238, .16)); }
  .library-welcome__avatar-wrap :global(.library-welcome__avatar) { position: relative; z-index: 1; border: 1px solid var(--border); border-radius: var(--radius-lg); box-shadow: 0 10px 24px rgba(0, 0, 0, .28), inset 0 1px 0 rgba(255, 255, 255, .12); overflow: hidden; }
  :global([data-theme="light"]) .library-welcome__mark { border-color: rgba(15, 18, 25, .08); color: #c81e3b; box-shadow: 0 10px 24px rgba(15, 18, 28, .12), inset 0 1px 0 rgba(255, 255, 255, .7); }
  :global([data-theme="light"]) .library-welcome--bili .library-welcome__mark { color: #b9325f; }
  :global([data-theme="light"]) .library-welcome__avatar-wrap :global(.library-welcome__avatar) { box-shadow: 0 10px 24px rgba(15, 18, 28, .12); }
  .library-welcome__copy { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 4px; }
  .library-welcome__eyebrow { display: inline-flex; align-items: center; gap: 6px; color: var(--text-secondary); font-size: 11px; font-weight: 500; line-height: 1.3; }
  .library-welcome__dot { flex: none; width: 7px; height: 7px; border-radius: 50%; background: var(--welcome-accent); box-shadow: 0 0 8px var(--welcome-accent); }
  .library-welcome__name-line { min-width: 0; display: flex; flex-wrap: wrap; align-items: center; gap: 4px 6px; }
  .library-welcome h2 { max-width: 100%; min-width: 0; margin: 0; color: var(--text); font-size: 18px; font-weight: 700; line-height: 1.25; overflow-wrap: anywhere; }
  .library-welcome__name-line :global(.identity-badge) { display: inline-flex; align-items: center; flex: none; padding: 1px 7px; border: 1px solid var(--welcome-pill-border); border-radius: 999px; background: var(--welcome-pill); color: var(--text-secondary); font-size: 10px; font-weight: 500; line-height: 1.35; white-space: nowrap; }
  .library-welcome__name-line :global(.identity-badge.library-welcome__level) { background: var(--welcome-accent-soft); border-color: var(--welcome-accent-border); color: var(--welcome-accent); font-weight: 700; }
  .library-welcome__meta { margin: 0; color: var(--text-secondary); font-size: 12px; line-height: 1.5; }
  .library-welcome__social { display: block; overflow: hidden; color: var(--text-secondary); font-size: 12px; line-height: 1.45; font-variant-numeric: tabular-nums; text-overflow: ellipsis; white-space: nowrap; }
  .library-welcome__social strong { color: var(--text); font-weight: 500; }
  .library-welcome__bio { margin: 0; display: block; overflow: hidden; color: var(--text-secondary); font-size: 12px; line-height: 1.45; text-overflow: ellipsis; white-space: nowrap; }
  .library-welcome__perks { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 2px; }
  .library-welcome__perk { display: inline-flex; align-items: center; gap: 5px; padding: 3px 8px; border: 1px solid var(--welcome-pill-border); border-radius: 999px; background: var(--welcome-pill); color: var(--text-secondary); font-size: 11px; line-height: 1.35; white-space: nowrap; }
  .library-welcome__perk :global(svg) { flex: none; }
  .library-welcome__actions { min-width: 0; display: flex; align-items: center; gap: 8px; }
  .library-welcome__actions button { flex: 1 1 0; min-width: 0; min-height: 40px; display: inline-flex; align-items: center; justify-content: center; padding: 0 16px; border-radius: 999px; font: inherit; font-size: 13px; font-weight: 500; line-height: 1.2; white-space: nowrap; cursor: pointer; transition: background-color .18s ease, border-color .18s ease, color .18s ease, transform .18s ease; }
  .library-welcome__actions .library-welcome__primary { border: 0; background: var(--accent); color: #fff; box-shadow: 0 6px 16px rgba(230, 0, 18, .18); }
  .library-welcome__actions .library-welcome__primary:hover { background: var(--accent-hover); }
  .library-welcome__actions .library-welcome__bili-btn { border: 1px solid var(--welcome-accent-border); background: var(--welcome-accent-soft); color: #ff9ec1; }
  .library-welcome__actions .library-welcome__bili-btn:hover { border-color: rgba(251, 114, 153, .52); background: rgba(251, 114, 153, .24); }
  :global([data-theme="light"]) .library-welcome__actions .library-welcome__bili-btn { color: #b9325f; background: rgba(251, 114, 153, .12); }
  .library-welcome__actions .library-welcome__ghost { border: 1px solid var(--welcome-ghost-border); background: var(--welcome-ghost-bg); color: var(--text); }
  .library-welcome__actions .library-welcome__ghost:hover { border-color: var(--welcome-accent-border); background: var(--welcome-ghost-hover); }
  .library-welcome__actions button:active { transform: scale(.98); }
  .library-welcome__actions button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (max-width: 899px) {
    .library-welcome__actions button { min-height: 44px; }
  }
  @media (min-width: 900px) {
    .library-welcome__content { display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: center; gap: 20px; padding: 20px 24px; }
    .library-welcome__main { gap: 16px; }
    .library-welcome__mark-wrap { width: 72px; height: 72px; }
    .library-welcome__avatar-wrap { --profile-avatar-size: 72px; }
    .library-welcome h2 { font-size: 20px; }
    .library-welcome__meta, .library-welcome__social, .library-welcome__bio { font-size: 13px; }
    .library-welcome__actions { gap: 10px; }
    .library-welcome__actions button { flex: none; padding: 0 20px; }
  }
  @media (min-width: 1200px) {
    .library-welcome__content { gap: 28px; padding: 24px 28px; }
    .library-welcome__main { gap: 18px; }
    .library-welcome__mark-wrap { width: 80px; height: 80px; }
    .library-welcome__avatar-wrap { --profile-avatar-size: 80px; }
    .library-welcome h2 { font-size: 22px; }
    .library-welcome__actions button { min-height: 42px; padding: 0 22px; font-size: 14px; }
  }
  @media (prefers-reduced-motion: reduce) {
    .library-welcome__actions button { transition: none; }
    .library-welcome__actions button:active { transform: none; }
  }
</style>
