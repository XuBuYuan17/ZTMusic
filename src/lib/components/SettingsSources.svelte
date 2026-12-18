<script lang="ts">
  import { responsive } from '../utils/responsive.ts'
  import { isTauriRuntime } from '../utils/runtime.ts'
  import { getBooleanSetting } from '../utils/settings.ts'
  import { listSourcePlugins } from '../player/source-plugins.ts'
  import { sourceStatus } from '../stores/source-status.svelte.ts'
  import { t } from '../i18n/index.svelte.ts'
  import Icon from './ui/Icon.svelte'
  import BilibiliSettings from './BilibiliSettings.svelte'
  import LxSourceSettings from './LxSourceSettings.svelte'
  import SourcePluginSettings from './SourcePluginSettings.svelte'

  type SourceSubpage = 'bili' | 'lx' | 'plugins'

  let { onBack }: { onBack?: () => void } = $props()

  let subpage = $state<SourceSubpage | null>(null)
  let revision = $state(0)

  const subpageTitle = $derived(
    subpage === 'bili' ? 'B 站音源'
      : subpage === 'lx' ? '落雪自定义音源'
        : subpage === 'plugins' ? t('sourcePlugins.plugins') : '',
  )
  const biliSummary = $derived(
    sourceStatus.biliConnected === true ? '已登录'
      : sourceStatus.biliConnected === false ? '未登录' : '检测中',
  )
  const entries = $derived.by(() => {
    revision
    const lxEnabled = getBooleanSetting('lx_sources_enabled', 'false')
    const pluginCount = listSourcePlugins().filter(item => item.enabled).length
    return [
      { id: 'bili' as const, icon: 'bilibili', title: 'B 站音源', description: '账号登录、收藏夹与多 P 音频', value: biliSummary, active: sourceStatus.biliConnected === true },
      ...(isTauriRuntime() ? [] : [{ id: 'lx' as const, icon: 'audio-quality', title: '落雪自定义音源', description: '导入自定义脚本，扩展在线解析', value: lxEnabled ? '已开启' : '已关闭', active: lxEnabled }]),
      { id: 'plugins' as const, icon: 'settings', title: t('sourcePlugins.plugins'), description: '第三方解析服务与调用顺序', value: `${pluginCount} 个启用`, active: pluginCount > 0 },
    ]
  })

  function open(next: SourceSubpage): void {
    subpage = next
    revision++
  }

  function leave(): void {
    subpage = null
    revision++
  }
</script>

<div class="sources-settings">
  {#if !$responsive.isMobile}
    <h1 class="sources-title">{subpage ? subpageTitle : t('settings.category.sources')}</h1>
  {/if}
  <div class="sources-back-wrap">
    <button class="sources-back" type="button" onclick={() => (subpage ? leave() : onBack?.())}>
      <Icon name="chevron-left" fill="none" size={20} />
      <strong>{subpage ? t('settings.category.sources') : t('settings.back')}</strong>
    </button>
  </div>

  {#if subpage}
    <section class="sources-section" aria-label={subpageTitle}>
      <div class="sources-detail">
        {#if subpage === 'bili'}
          <BilibiliSettings />
        {:else if subpage === 'lx'}
          <LxSourceSettings />
        {:else if subpage === 'plugins'}
          <SourcePluginSettings mobile={$responsive.isMobile} />
        {/if}
      </div>
    </section>
  {:else}
    <section class="sources-section" aria-labelledby="sources-heading">
      <h2 id="sources-heading">{t('settings.section.sources')}</h2>
      <div class="sources-list">
        {#each entries as entry (entry.id)}
          <button type="button" class="sources-entry" onclick={() => open(entry.id)}>
            <span class="sources-entry__icon" aria-hidden="true"><Icon name={entry.icon} fill="none" size={21} /></span>
            <span class="sources-entry__copy">
              <strong>{entry.title}</strong>
              <span>{entry.description}</span>
            </span>
            <span class="sources-entry__value" class:is-on={entry.active}>{entry.value}</span>
            <span class="sources-entry__chevron" aria-hidden="true"><Icon name="chevron-right" fill="none" size={17} /></span>
          </button>
        {/each}
      </div>
    </section>
  {/if}
</div>

<style>
  .sources-settings { display: grid; gap: 24px; min-width: 0; }
  .sources-title { margin: 0; font-size: 2.125rem; line-height: 1.2; }
  .sources-back-wrap { overflow: hidden; border-radius: var(--radius-md); background: var(--settings-group, var(--bg)); }
  .sources-back {
    position: relative;
    box-sizing: border-box;
    width: 100%;
    min-height: 52px;
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 16px;
    border: 0;
    background: transparent;
    color: var(--md-primary, var(--accent));
    font: inherit;
    text-align: left;
    cursor: pointer;
  }
  .sources-back:active { background: var(--bg-hover); }
  .sources-back:focus-visible { outline: 2px solid var(--md-primary, var(--accent)); outline-offset: -3px; }
  .sources-back strong { font-size: 1.0625rem; line-height: 1.4; font-weight: 400; }
  .sources-back :global(svg) { color: inherit; opacity: 1; }
  .sources-section { display: grid; gap: 8px; min-width: 0; }
  .sources-section > h2 { margin: 0; padding: 0 16px; color: var(--text-secondary); font-size: 0.8125rem; line-height: 1.5; font-weight: 400; }
  .sources-list { overflow: hidden; border-radius: var(--radius-md); background: var(--settings-group, var(--bg)); }
  .sources-entry {
    position: relative;
    box-sizing: border-box;
    width: 100%;
    min-height: 54px;
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 16px;
    border: 0;
    background: transparent;
    color: var(--text);
    font: inherit;
    text-align: left;
    cursor: pointer;
  }
  .sources-entry + .sources-entry::before { content: ''; position: absolute; top: 0; left: 58px; right: 0; height: 1px; background: var(--border); }
  .sources-entry:active { background: var(--bg-hover); }
  .sources-entry:focus-visible { outline: 2px solid var(--md-primary, var(--accent)); outline-offset: -3px; }
  .sources-entry__icon { display: grid; place-items: center; flex: 0 0 30px; height: 30px; color: var(--md-primary, var(--accent)); }
  .sources-entry__copy { flex: 1; min-width: 0; display: grid; gap: 3px; }
  .sources-entry__copy strong { font-size: 1.0625rem; line-height: 1.35; font-weight: 400; }
  .sources-entry__copy span { overflow: hidden; color: var(--text-secondary); font-size: 0.8125rem; line-height: 1.4; text-overflow: ellipsis; white-space: nowrap; }
  .sources-entry__value { flex: none; max-width: 34%; overflow: hidden; color: var(--text-secondary); font-size: 0.8125rem; line-height: 1.4; text-align: right; text-overflow: ellipsis; white-space: nowrap; }
  .sources-entry__value.is-on { color: var(--md-primary, var(--accent)); }
  .sources-entry__chevron { flex: none; display: grid; place-items: center; color: var(--text-tertiary); opacity: 0.55; }
  .sources-detail { overflow: hidden; border-radius: var(--radius-md); background: var(--settings-group, var(--bg)); }
  :global(html.mobile-runtime) .sources-entry { min-height: 56px; }
</style>
