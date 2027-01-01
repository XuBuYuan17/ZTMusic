<script lang="ts">
  import pkg from '../../../package.json'
  import appIcon from '../../../src-tauri/icons/icon.png'
  import { checkForUpdates, RELEASES_URL, type UpdateResult } from '../services/update-check.ts'
  import { openExternal } from '../utils/open-external.ts'
  import Icon from '../components/ui/Icon.svelte'

  const appVersion = pkg.version
  const repositoryUrl = 'https://github.com/XuBuYuan17/ZTMusic'
  const contributors = [
    { name: 'XuBuYuan17（本人）', url: 'https://github.com/XuBuYuan17' },
    { name: 'Claude Code', url: 'https://claude.com/product/claude-code' },
    { name: 'ChatGPT', url: 'https://chatgpt.com/' },
    { name: 'DeepSeek', url: 'https://www.deepseek.com/' },
    { name: 'LongChat', url: 'https://github.com/lm-sys/LongChat' },
  ]
  const stack = [
    { name: 'Svelte 5', note: '界面与状态' },
    { name: 'Vite 8', note: '构建' },
    { name: 'Tauri 2', note: '桌面外壳' },
    { name: 'Rust', note: '原生桥接' },
    { name: 'TypeScript', note: '类型' },
    { name: 'Motion', note: '动画' },
    { name: 'SQLocal', note: '本地存储' },
  ]
  const hostOf = (url: string): string => {
    try { return new URL(url).hostname.replace(/^www\./, '') } catch { return url }
  }
  let checking = $state(false)
  let update = $state<UpdateResult | null>(null)
  let updateError = $state('')
  let linkError = $state('')

  const updateMessage = $derived.by(() => {
    if (updateError) return updateError
    if (!update) return ''
    if (update.status === 'none') return '暂无正式发布版本'
    if (update.status === 'newer') return `发现正式版本 ${update.version}`
    if (update.status === 'same') return `当前版本号与正式版 ${update.version} 一致`
    if (update.status === 'ahead') return `当前版本号高于正式版 ${update.version}`
    return `最新正式版：${update.version}，请前往发布页查看`
  })

  async function checkUpdates(): Promise<void> {
    if (checking) return
    checking = true
    update = null
    updateError = ''
    try { update = await checkForUpdates(appVersion) }
    catch { updateError = '检查失败，请检查网络后重试' }
    finally { checking = false }
  }

  function openLink(url: string): void {
    linkError = ''
    void openExternal(url).catch(() => { linkError = '无法打开链接，请稍后重试' })
  }
</script>

<div class="about-page fade-in">
  <section class="about-hero" aria-label="关于哲听">
    <div class="about-hero__copy">
      <span class="about-eyebrow">关于哲听</span>
      <div class="about-title"><h1>哲听</h1><span class="about-version">v{appVersion}</span></div>
      <p class="about-tagline">一个安静的网易云音乐客户端</p>
      <p class="about-meta">ZTMusic<span aria-hidden="true">·</span>开源<span aria-hidden="true">·</span>个人项目</p>
    </div>
    <div class="about-record" aria-hidden="true">
      <div class="about-record__disc">
        <span class="about-record__label"><img class="about-icon" src={appIcon} alt="" decoding="async" /></span>
      </div>
    </div>
  </section>

  <section class="about-quote" aria-labelledby="about-author">
    <h2 id="about-author">作者的话</h2>
    <p>最初只是想给自己做一个安静的听歌工具，后来慢慢有了更多功能。希望你能在这里找到喜欢的音乐，也欢迎一起参与改进。</p>
    <span class="about-quote__sign">— XuBuYuan17</span>
  </section>

  <div class="about-layout">
    <div class="about-column">
      <section class="about-card" aria-label="版本与更新">
        <h2>版本与更新</h2>
        <button class="about-row about-row--primary" type="button" onclick={checkUpdates} disabled={checking}>
          <span class="about-row__icon"><Icon name="refresh" size={17} /></span>
          <span class="about-row__copy"><strong>检查更新</strong><small>对比最新正式版本</small></span>
          <span class="about-action">{checking ? '检查中…' : '检查'}</span>
        </button>
        {#if updateMessage}<p class="about-update-status" role="status">{updateMessage}</p>{/if}
        {#if update && update.status !== 'none'}
          <button class="about-row" type="button" onclick={() => openLink(RELEASES_URL)}>
            <span class="about-row__icon"><Icon name="link" size={17} /></span>
            <span class="about-row__copy"><strong>版本发布页</strong><small>查看更新和可用安装包</small></span>
            <span class="about-chevron" aria-hidden="true">›</span>
          </button>
        {/if}
      </section>

      <section class="about-card" aria-label="社区与项目">
        <h2>社区与项目</h2>
        <div class="about-row about-row--static">
          <span class="about-row__icon"><Icon name="messages" size={17} /></span>
          <span class="about-row__copy"><strong>群组</strong></span>
          <span class="about-secondary">暂无群组</span>
        </div>
        <button class="about-row" type="button" onclick={() => openLink(repositoryUrl)}>
          <span class="about-row__icon"><Icon name="link" size={17} /></span>
          <span class="about-row__copy"><strong>项目主页</strong><small>GitHub · ZTMusic</small></span>
          <span class="about-chevron" aria-hidden="true">›</span>
        </button>
        {#if linkError}<p class="about-error" role="alert">{linkError}</p>{/if}
      </section>

      <section class="about-card" aria-labelledby="about-disclaimer">
        <h2 id="about-disclaimer">免责声明</h2>
        <p>哲听不提供音乐内容本身，播放、登录、歌单和歌词等能力来自第三方接口与网易云账号状态。音乐版权归网易云音乐及各版权方所有。</p>
        <p>本项目仅供个人学习与技术交流，请勿用于商业用途。使用时请遵守相关服务条款和版权规则。</p>
      </section>
    </div>

    <div class="about-column">
      <section class="about-card" aria-labelledby="about-contributors">
        <h2 id="about-contributors">贡献者</h2>
        <div class="about-people">
          {#each contributors as contributor, i (contributor.name)}
            <button class="about-person" class:about-person--lead={i === 0} type="button" title={contributor.url} onclick={() => openLink(contributor.url)}>
              <span class="about-person__avatar" aria-hidden="true">{contributor.name.charAt(0)}</span>
              <span class="about-person__copy"><strong class="settings-button-label">{contributor.name}</strong><small>{hostOf(contributor.url)}</small></span>
            </button>
          {/each}
        </div>
      </section>

      <section class="about-card" aria-labelledby="about-stack">
        <h2 id="about-stack">技术栈与开源</h2>
        <div class="about-stack">{#each stack as item}<div><strong>{item.name}</strong><small>{item.note}</small></div>{/each}</div>
      </section>
    </div>
  </div>

  <section class="about-card about-license" aria-labelledby="about-license">
    <h2 id="about-license">开源许可</h2>
    <div class="about-license__body">
      <p>本应用使用 HarmonyOS Sans 字体，Copyright 2021 Huawei Device Co., Ltd.，依 HarmonyOS Sans Fonts License Agreement 授权随包分发，字体文件未经修改。完整条款见 <code>fonts/HarmonyOS-Sans-LICENSE.txt</code>。</p>
      <div class="about-license__side">
        <p>部分图标使用 Material Symbols，遵循 Apache License 2.0；许可文件见 <code>licenses/Material-Symbols-LICENSE.txt</code>。</p>
        <button class="about-inline-link" type="button" onclick={() => openLink('https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced')}><span class="settings-button-label">NeteaseCloudMusicApi Enhanced</span></button>
      </div>
    </div>
  </section>
</div>

<style>
  .about-page { display: grid; gap: 14px; max-width: 1040px; margin: 0 auto; padding-bottom: 32px; }

  .about-hero { position: relative; display: flex; align-items: center; justify-content: space-between; gap: 24px; min-height: 236px; padding: 28px 34px; overflow: hidden; border: 1px solid var(--border); border-radius: var(--radius-xl); background: radial-gradient(120% 150% at 100% 0%, color-mix(in srgb, var(--accent) 14%, transparent), transparent 56%), linear-gradient(180deg, rgba(255, 255, 255, .035), rgba(255, 255, 255, 0) 46%), var(--bg-elevated); box-shadow: var(--shadow-sm), inset 0 1px 0 rgba(255, 255, 255, .04); }
  :global([data-theme="light"]) .about-hero { box-shadow: var(--shadow-sm), inset 0 1px 0 rgba(255, 255, 255, .7); }
  .about-hero__copy { position: relative; z-index: 1; min-width: 0; display: grid; gap: 8px; }
  .about-eyebrow { color: var(--accent); font-size: 12px; font-weight: 700; letter-spacing: .08em; }
  .about-title { display: flex; align-items: center; flex-wrap: wrap; gap: 12px; }
  .about-title h1 { margin: 0; font-size: clamp(34px, 4vw, 46px); line-height: 1.08; letter-spacing: 0; }
  .about-version { flex: none; padding: 3px 11px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-surface); color: var(--text-secondary); font-size: 12px; font-weight: 500; font-variant-numeric: tabular-nums; }
  .about-tagline { margin: 0; color: var(--text-secondary); font-size: 15px; line-height: 1.5; }
  .about-meta { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; margin: 2px 0 0; color: var(--text-tertiary); font-size: 12px; }
  .about-meta span { opacity: .55; }

  .about-record { position: relative; flex: none; width: 190px; height: 190px; margin-right: 6px; }
  .about-record__disc { position: relative; width: 100%; height: 100%; display: grid; place-items: center; border-radius: 50%; background: repeating-radial-gradient(circle at 50% 50%, #19191c 0 2px, #232327 2px 4px); box-shadow: 0 22px 44px rgba(0, 0, 0, .28), inset 0 0 0 1px rgba(255, 255, 255, .08); }
  .about-record__disc::before { content: ''; position: absolute; inset: 0; border-radius: 50%; background: conic-gradient(from 215deg, rgba(255, 255, 255, .12), transparent 22%, rgba(255, 255, 255, .05) 52%, transparent 78%); pointer-events: none; }
  .about-record__disc::after { content: ''; position: absolute; inset: 14px; border-radius: 50%; border: 1px solid rgba(255, 255, 255, .06); pointer-events: none; }
  .about-record__label { position: relative; z-index: 1; width: 42%; height: 42%; display: grid; place-items: center; border-radius: 50%; background: var(--bg-elevated); box-shadow: 0 0 0 2px var(--accent-bg-hover), 0 4px 12px rgba(0, 0, 0, .24); }
  .about-icon { display: block; width: 64%; height: 64%; object-fit: contain; }
  :global([data-theme="dark"]) .about-icon { filter: invert(1); }

  .about-quote { position: relative; display: grid; gap: 6px; padding: 22px 28px 20px 32px; overflow: hidden; border: 1px solid var(--border); border-radius: var(--radius-xl); background: var(--bg-elevated); box-shadow: var(--shadow-sm); }
  .about-quote::before { content: '“'; position: absolute; left: 14px; top: -2px; color: var(--accent); font-family: Georgia, 'Times New Roman', serif; font-size: 72px; line-height: 1; opacity: .22; pointer-events: none; }
  .about-quote h2 { margin: 0; color: var(--text-tertiary); font-size: 12px; font-weight: 500; letter-spacing: .04em; }
  .about-quote p { position: relative; margin: 0; max-width: 820px; color: var(--text); font-size: 17px; line-height: 1.85; }
  .about-quote__sign { justify-self: end; color: var(--text-secondary); font-size: 12px; }

  .about-layout { display: grid; grid-template-columns: minmax(0, 1.04fr) minmax(0, .96fr); gap: 14px; align-items: start; }
  .about-column { min-width: 0; display: grid; gap: 14px; align-content: start; }
  .about-card { min-width: 0; display: grid; gap: 8px; padding: 18px 18px 16px; border: 1px solid var(--border); border-radius: var(--radius-xl); background: var(--bg-elevated); box-shadow: var(--shadow-sm); }
  .about-card h2 { margin: 0 0 2px; color: var(--text); font-size: 16px; font-weight: 700; letter-spacing: 0; }
  .about-card p { margin: 0; color: var(--text-secondary); font-size: 13px; line-height: 1.8; }
  .about-card code { padding: 1px 5px; border-radius: var(--radius-xs); background: var(--bg-surface); color: var(--text); font-size: 11px; overflow-wrap: anywhere; }

  .about-row { box-sizing: border-box; width: 100%; min-height: 58px; display: flex; align-items: center; gap: 12px; padding: 10px 12px; border: 0; border-radius: var(--radius-md); background: transparent; color: var(--text); text-align: left; font: inherit; transition: background-color var(--dur-fast) var(--ease-out); }
  .about-row__icon { flex: none; width: 34px; height: 34px; display: grid; place-items: center; border-radius: var(--radius-sm); background: var(--bg-surface); color: var(--text-secondary); }
  .about-row--primary .about-row__icon { background: var(--accent-bg); color: var(--accent); }
  .about-row__copy { flex: 1 1 auto; min-width: 0; display: grid; gap: 2px; }
  .about-row strong { font-size: 14px; font-weight: 500; }
  .about-row small, .about-secondary { color: var(--text-secondary); font-size: 12px; line-height: 1.5; }
  .about-row--static { cursor: default; }
  .about-action { flex: none; padding: 5px 12px; border-radius: 999px; background: var(--accent-bg); color: var(--accent); font-size: 12px; font-weight: 500; transition: background-color var(--dur-fast) var(--ease-out); }
  .about-row:not(:disabled):hover { background: var(--bg-hover); }
  .about-row:not(:disabled):hover .about-action { background: var(--accent-bg-hover); }
  .about-row:disabled { opacity: .65; }
  .about-chevron { flex: none; color: var(--text-tertiary); font-size: 20px; line-height: 1; }
  .about-update-status { margin: 0; padding: 0 12px 6px 58px; color: var(--text-secondary); font-size: 12px; line-height: 1.5; }
  .about-error { margin: 0; padding: 0 12px 4px 58px; color: var(--danger); font-size: 12px; }

  .about-people { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
  .about-person { min-width: 0; display: flex; align-items: center; gap: 10px; padding: 9px 10px; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-surface); color: var(--text); text-align: left; font: inherit; transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out); }
  .about-person__avatar { flex: none; width: 32px; height: 32px; display: grid; place-items: center; border-radius: 50%; background: var(--bg-layer); color: var(--text-secondary); font-size: 12px; font-weight: 700; }
  .about-person--lead .about-person__avatar { background: var(--accent-bg-hover); color: var(--accent); }
  .about-person__copy { min-width: 0; display: grid; gap: 1px; }
  .about-person__copy strong { overflow: hidden; color: var(--text); font-size: 13px; font-weight: 500; line-height: 1.35; text-overflow: ellipsis; white-space: nowrap; }
  .about-person__copy small { overflow: hidden; color: var(--text-tertiary); font-size: 11px; line-height: 1.3; text-overflow: ellipsis; white-space: nowrap; }
  .about-person:hover { border-color: var(--border-strong); background: var(--bg-hover); }
  .about-person:hover .about-person__copy strong { color: var(--accent); }

  .about-stack { display: grid; grid-template-columns: repeat(auto-fill, minmax(118px, 1fr)); gap: 8px; }
  .about-stack > div { display: grid; gap: 2px; padding: 10px 12px; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-surface); }
  .about-stack strong { font-size: 13px; font-weight: 500; color: var(--text); }
  .about-stack small { font-size: 11px; color: var(--text-tertiary); line-height: 1.3; }

  .about-license__body { display: grid; grid-template-columns: minmax(0, 1.05fr) minmax(0, .95fr); gap: 24px; align-items: start; }
  .about-license__side { min-width: 0; display: grid; gap: 8px; }
  .about-license p { color: var(--text-tertiary); font-size: 12px; line-height: 1.75; }
  .about-inline-link { justify-self: start; min-height: 32px; padding: 0; background: transparent; color: var(--accent); font-size: 13px; font-weight: 500; text-align: left; }
  .about-inline-link:hover { text-decoration: underline; }

  .about-row:focus-visible, .about-inline-link:focus-visible, .about-person:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  :global(html.mobile-runtime) .about-person { min-height: 48px; }
  @media (max-width: 820px) {
    .about-page { gap: 12px; padding-bottom: 24px; }
    .about-hero { min-height: 0; gap: 14px; padding: 20px 18px; }
    .about-record { width: 112px; height: 112px; margin-right: 0; }
    .about-tagline { font-size: 14px; }
    .about-quote { padding: 18px 18px 16px 22px; }
    .about-quote p { font-size: 15px; line-height: 1.8; }
    .about-layout, .about-license__body { grid-template-columns: minmax(0, 1fr); gap: 12px; }
    .about-column { gap: 12px; }
    .about-card { padding: 14px; }
    .about-people { grid-template-columns: minmax(0, 1fr); }
    .about-stack { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  }
</style>
