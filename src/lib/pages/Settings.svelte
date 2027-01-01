<script lang="ts">
  import { auth } from '../stores/auth.svelte.ts'
  import { t } from '../i18n/index.svelte.ts'
  import { DEFAULT_API_BASE, useSettings } from '../composables/useSettings.svelte.ts'
  import { wallpaper } from '../stores/wallpaper.svelte.ts'
  import { formatWallpaperSize } from '../services/wallpaper-storage.ts'
  import { ACCENT_THEME_OPTIONS } from '../theme/accent.ts'
  import { SETTINGS_CATEGORIES, settingsCategoryGroups, settingsSummaries, settingsView, type SettingsCategory } from './settings-navigation.ts'
  import { settingsFields, settingOptions, settingValueForLayout, type SettingField } from '../settings/definitions.ts'
  import { QUALITY_OPTIONS } from '../player/quality.ts'
  import { useLayoutSurface } from '../app/layout-surface.ts'
  const layoutSurface = useLayoutSurface()
  const mobile = $derived(layoutSurface() === 'mobile')
  import { listSourcePlugins } from '../player/source-plugins.ts'
  import { engine } from '../player/engine.ts'
  import pkg from '../../../package.json'
  import Icon from '../components/ui/Icon.svelte'
  import ToggleSwitch from '../components/ui/ToggleSwitch.svelte'
  import SettingSelect from '../components/SettingSelect.svelte'
  import AndroidPlayerSettings from '../components/AndroidPlayerSettings.svelte'
  import SettingsSources from '../components/SettingsSources.svelte'
  import PlaylistGroupsSettings from '../components/PlaylistGroupsSettings.svelte'
  import ZtAccountSettings from '../components/ZtAccountSettings.svelte'
  import AutostartSetting from '../components/AutostartSetting.svelte'
  import AboutPage from './AboutPage.svelte'
  import MobileDockSettings from '../components/MobileDockSettings.svelte'
  import DevicePairing from '../components/DevicePairing.svelte'
  import PlaybackDiagnostics from '../components/PlaybackDiagnostics.svelte'
  import FrameDiagnostics from '../components/FrameDiagnostics.svelte'
  import { getBooleanSetting, setBooleanSetting } from '../utils/settings.ts'

  let { theme = 'dark', accentTheme = 'red', onSetTheme, onSetAccentTheme, category = null, onNavigate, onBack, onOpenLogin }: {
    category?: SettingsCategory | null
    onNavigate?: (view: string) => void
    onBack?: () => void
    onOpenLogin?: () => void
    theme?: string
    accentTheme?: string
    onSetTheme?: (theme: string) => void
    onSetAccentTheme?: (theme: string) => void
  } = $props()

  let showDevicePairing = $state(false)
  const settings = useSettings()
  let loudnessNormalization = $state(getBooleanSetting('loudness_normalization', 'false'))
  let loudnessBusy = $state(false)
  let loudnessError = $state('')
  async function setLoudness(value: boolean): Promise<void> {
    if (loudnessBusy) return
    loudnessBusy = true
    loudnessError = ''
    try {
      if (!engine.setLoudnessEnabled) throw new Error('当前播放器不支持音量均衡')
      await engine.setLoudnessEnabled(value)
      loudnessNormalization = setBooleanSetting('loudness_normalization', value) === 'true'
    } catch { loudnessError = '音量均衡设置失败，请重试' }
    finally { loudnessBusy = false }
  }
  const summaries = $derived(settingsSummaries({
    theme,
    quality: t(QUALITY_OPTIONS.find(option => option.value === settings.preferredQuality)?.labelKey ?? settings.preferredQuality),
    pluginCount: category === null ? listSourcePlugins().filter(item => item.enabled).length : 0,
    locale: settings.currentLocale,
    loggedIn: auth.isLoggedIn,
    version: pkg.version,
  }, t))
  const currentCategory = $derived(SETTINGS_CATEGORIES.find(item => item.id === category))
  const fields = $derived(category && category !== 'dock' ? settingsFields(category) : [])

  function fieldValue(field: SettingField): string | boolean {
    return field.key === 'theme' ? theme : settings.fieldValue(field.key)
  }

  function fieldOptions(field: SettingField) {
    return field.kind === 'select' ? settingOptions(field, mobile).map(option => ({
      value: option.value, label: option.labelKey ? t(option.labelKey) : option.label ?? option.value,
    })) : []
  }

  function selectedValue(field: SettingField): string {
    const value = String(fieldValue(field))
    return field.kind === 'select' ? settingValueForLayout(field, value, mobile) : value
  }

  function changeField(field: SettingField, value: string | boolean): void {
    if (field.key === 'theme') onSetTheme?.(String(value))
    else settings.changeField(field.key, value)
  }
  let wallpaperInput = $state<HTMLInputElement | null>(null)
  let wallpaperStatus = $derived(
    wallpaper.error || (wallpaper.active
      ? `${wallpaper.kind === 'video' ? '视频' : '图片'} · ${wallpaper.name} · ${formatWallpaperSize(wallpaper.size)}`
      : '未设置'),
  )

  async function handleWallpaperFile(event: Event): Promise<void> {
    const input = event.currentTarget as HTMLInputElement
    const file = input.files?.[0]
    if (file) await wallpaper.selectFile(file)
    input.value = ''
  }

</script>

<div class="m-settings">
  {#if !mobile && category !== 'sources'}
    <h1 class="m-settings-title">{category === 'dock' ? '底栏' : currentCategory ? t(currentCategory.titleKey) : t('settings.title')}</h1>
  {/if}
  {#if category !== null && category !== 'sources'}
    <div class="m-settings-list">
      <button class="m-settings-row m-settings-entry m-settings-back" type="button" onclick={() => onBack?.()}>
        <Icon name="arrow-left" size={18} strokeWidth={2} />
        <strong>{t('settings.back')}</strong>
      </button>
    </div>
  {:else if category === null}
    {#each settingsCategoryGroups(engine.native === true) as group}
      <div class="m-settings-list m-settings-home">
        {#each group as item}
          <button class="m-settings-row m-settings-entry" type="button" onclick={() => onNavigate?.(settingsView(item.id))}>
            <span class="m-entry-icon"><Icon name={item.icon} fill="none" size={21} /></span>
            <strong>{t(item.titleKey)}</strong>
            <span class="m-row-value">{summaries[item.id]}</span>
          </button>
          {#if mobile && item.id === 'appearance'}
            <button class="m-settings-row m-settings-entry" type="button" onclick={() => onNavigate?.(settingsView('dock'))}>
              <span class="m-entry-icon"><Icon name="grid" fill="none" size={21} /></span>
              <strong>底栏样式</strong>
              <span class="m-row-value">布局与导航</span>
            </button>
          {/if}
        {/each}
      </div>
    {/each}
  {/if}

  {#if category === 'sources'}
    <SettingsSources onBack={onBack} />
  {:else if category === 'dock'}
    <MobileDockSettings />
  {:else if category === 'about'}
    <AboutPage />
  {:else if currentCategory && (category !== 'android' || engine.native)}
    <section class="m-settings-section" aria-labelledby="settings-category-title">
      <h2 id="settings-category-title">{t(currentCategory.sectionKey)}</h2>
      {#if category === 'android'}
        <div class="m-android-content"><AndroidPlayerSettings mobile /></div>
      {:else}
        <div class="m-settings-list">
          {#each fields as field (field.key)}
            {#if mobile && field.kind !== 'boolean'}
              <div class="m-settings-row m-settings-row--select" data-setting-key={field.key}>
                <SettingSelect fullRow label={t(field.labelKey)} rowHint={field.descriptionKey ? t(field.descriptionKey) : undefined}
                  value={selectedValue(field)} options={fieldOptions(field)} onChange={value => changeField(field, value)} />
              </div>
            {:else}
              <div class="m-settings-row" data-setting-key={field.key}>
                <div class="m-settings-copy">
                  <strong>{t(field.labelKey)}</strong>
                  {#if field.descriptionKey}<span>{t(field.descriptionKey)}</span>{/if}
                </div>
                {#if field.kind === 'boolean'}
                  <ToggleSwitch label={t(field.labelKey)} checked={fieldValue(field) === true} onText={t('common.on')} offText={t('common.off')}
                    onToggle={() => changeField(field, !fieldValue(field))} />
                {:else}
                  <SettingSelect label={t(field.labelKey)} value={selectedValue(field)} options={fieldOptions(field)} onChange={value => changeField(field, value)} />
                {/if}
              </div>
            {/if}
          {/each}
          {#if category === 'general'}<AutostartSetting />{/if}
          {#if category === 'playback'}
            <div class="m-settings-row">
              <div class="m-settings-copy"><strong>音量均衡（实验）</strong><span>根据歌曲响度信息降低音量，不支持的音源保持原音量</span>{#if loudnessError}<span role="alert">{loudnessError}</span>{/if}</div>
              <ToggleSwitch label="音量均衡" checked={loudnessNormalization} disabled={loudnessBusy} onToggle={() => setLoudness(!loudnessNormalization)} />
            </div>
          {/if}
          {#if category === 'appearance'}
      <div class="m-settings-subhead">配色</div>
      {#if mobile}
        <SettingSelect fullRow label="强调色" description="也可以跟随正在播放的封面" value={accentTheme} options={ACCENT_THEME_OPTIONS}
          onChange={value => onSetAccentTheme?.(value)} />
      {:else}
        <div class="m-settings-row m-settings-row--palette">
          <div class="m-settings-copy">
            <strong>强调色</strong>
            <span>也可以跟随正在播放的封面</span>
          </div>
          <div class="m-accent-picker" role="radiogroup" aria-label="主题配色">
            {#each ACCENT_THEME_OPTIONS as option}
              <button
                type="button"
                role="radio"
                aria-label={option.label}
                aria-checked={accentTheme === option.value}
                class:active={accentTheme === option.value}
                title={option.label}
                onclick={() => onSetAccentTheme?.(option.value)}
              >
                <span class="m-accent-swatch" style={`--accent-preview:${option.preview}`} aria-hidden="true"></span>
                <span class="m-accent-name">{option.label}</span>
              </button>
            {/each}
          </div>
        </div>
      {/if}

      <div class="m-settings-subhead">背景</div>
      <div class="m-settings-row m-settings-row--wallpaper">
        <div class="m-settings-copy">
          <strong>自定义壁纸</strong>
          <span class:error={wallpaper.error}>{wallpaperStatus}</span>
        </div>
        <div class="m-inline-actions">
          <input bind:this={wallpaperInput} class="m-file-input" type="file" accept="image/*,video/*" onchange={handleWallpaperFile} />
          <button class="m-text-action" type="button" disabled={wallpaper.loading} onclick={() => wallpaperInput?.click()}>
            <span class="settings-button-label">{wallpaper.loading ? '处理中…' : wallpaper.active ? '更换' : '选择'}</span>
          </button>
          {#if wallpaper.active}
            <button class="m-text-action muted" type="button" disabled={wallpaper.loading} onclick={() => wallpaper.clear()}><span class="settings-button-label">移除</span></button>
          {/if}
        </div>
      </div>

      {#if wallpaper.kind === 'video'}
        <div class="m-settings-row">
          <div class="m-settings-copy">
            <strong>播放动态壁纸</strong>
            <span>后台时自动暂停</span>
          </div>
          <ToggleSwitch label="播放动态壁纸" checked={wallpaper.videoPlaying} onToggle={() => wallpaper.setVideoPlaying(!wallpaper.videoPlaying)} />
        </div>
      {/if}

          {:else if category === 'data'}
      <button class="m-settings-row m-settings-row--button" type="button" onclick={() => onOpenLogin?.()}>
        <div class="m-settings-copy">
          <strong>网易云账号</strong>
          <span>{auth.isLoggedIn ? `已登录：${auth.user?.nickname || '网易云用户'}` : '扫码登录网易云，同步歌单与每日推荐'}</span>
        </div>
        <span class="m-row-value action">{auth.isLoggedIn ? '切换账号' : '扫码登录'}</span>
      </button>
      <button class="m-settings-row m-settings-row--button" type="button" onclick={settings.handleClearHistory}>
        <div class="m-settings-copy">
          <strong>{t('settings.clearHistory', '清除播放历史')}</strong>
          <span>{t('settings.clearHistoryDesc', '删除所有本地播放记录')}</span>
        </div>
        <span class="m-row-value danger">{settings.clearMsg || t('settings.clear', '清除')}</span>
      </button>

      {#if auth.isLoggedIn}
        <button class="m-settings-row m-settings-row--button" type="button" aria-expanded={showDevicePairing} onclick={() => showDevicePairing = !showDevicePairing}>
          <div class="m-settings-copy"><strong>授权另一台哲听</strong><span>扫码登录并迁移所选数据</span></div>
        </button>
        {#if showDevicePairing}<div class="m-device-pairing"><DevicePairing role="approve" /></div>{/if}

        <button class="m-settings-row m-settings-row--button" type="button" onclick={() => auth.refreshVipInfo()}>
          <div class="m-settings-copy">
            <strong>会员状态</strong>
            <span>用于判断高音质等账号权限</span>
          </div>
          <span class="m-row-value">{auth.vipLabel}</span>
        </button>

        <button class="m-settings-row m-settings-row--button" type="button" onclick={settings.handleCheckCookie}>
          <div class="m-settings-copy">
            <strong>登录状态</strong>
            <span>检查当前 Cookie 是否仍然有效</span>
          </div>
          <span class="m-row-value action">{settings.cookieCheckMsg || '检测'}</span>
        </button>
      {/if}

          {:else if category === 'advanced'}
      <div class="m-developer-content">
        <div class="m-settings-row m-settings-row--stacked">
          <div class="m-settings-copy">
            <strong>API 后端地址</strong>
            <span>修改后自动保存并生效</span>
          </div>
          <input type="url" aria-label="API 后端地址" class="m-settings-input" placeholder="https://your-api-server.com" value={settings.apiBaseValue} oninput={(e) => settings.handleSetApiBase((e.target as HTMLInputElement).value)} />
          <small class="m-api-hint">{DEFAULT_API_BASE}{#if settings.apiBaseStatus} · {settings.apiBaseStatus}{/if}</small>
        </div>
        <button class="m-settings-row m-settings-row--button" type="button" onclick={settings.handleClearCache}>
          <div class="m-settings-copy"><strong>接口缓存</strong><span>当前 {settings.cacheSizeText}</span></div>
          <span class="m-row-value danger">{settings.clearCacheMsg || t('settings.clear', '清除')}</span>
        </button>
        <button class="m-settings-row m-settings-row--button" type="button" onclick={settings.handleClearIdbCache}>
          <div class="m-settings-copy"><strong>持久缓存</strong><span>歌曲 URL 与 API 响应 · {settings.idbCacheText}</span></div>
          <span class="m-row-value danger">{settings.idbCleared || t('settings.clear', '清除')}</span>
        </button>
        <PlaybackDiagnostics />
        <FrameDiagnostics />
      </div>

          {/if}
        </div>
      {/if}
    </section>
  {/if}
  {#if category === 'data'}<ZtAccountSettings />{/if}
  {#if category === 'data'}<PlaylistGroupsSettings />{/if}
  {#if category === 'playback'}<p class="m-settings-note">{t('settings.playbackNote')}</p>{/if}
  {#if category === 'data' && auth.isLoggedIn}
    <button class="m-logout" type="button" onclick={() => auth.logout()}><Icon name="logout" size={17} /><span class="settings-button-label">退出登录</span></button>
  {/if}
</div>

<style>
  .m-device-pairing { padding: 0 16px 10px; }
  .m-settings { --settings-group: #fff; display: grid; gap: 24px; max-width: 840px; margin-inline: auto; padding-bottom: 24px; }
  :global(html[data-theme="dark"]) .m-settings { --settings-group: #1c1c1e; }
  :global(html:not(.mobile-runtime)) .m-settings { --md-primary: var(--accent); --md-primary-container: var(--settings-group); --md-surface: var(--settings-group); }
  @supports (color: color-mix(in srgb, red, blue)) { :global(html:not(.mobile-runtime)) .m-settings { --md-primary-container: color-mix(in srgb, var(--accent) 12%, var(--settings-group)); } }
  .m-settings-title { position: relative; margin: 0; padding-left: 14px; font-size: 2.125rem; line-height: 1.2; }
  .m-settings-title::before { content: ''; position: absolute; left: 0; top: 6px; bottom: 6px; width: 4px; border-radius: 999px; background: var(--md-primary); }
  .m-settings-row.m-settings-back { justify-content: flex-start; gap: 8px; min-height: 48px; color: var(--md-primary); }
  .m-settings-row.m-settings-back > :global(svg) { color: inherit; opacity: 1; }
  .m-settings-row:focus-visible { outline: 2px solid var(--md-primary); outline-offset: -3px; }
  .m-settings-section { display: grid; gap: 8px; min-width: 0; }
  .m-settings-section > h2 { margin: 0; padding: 0 16px; color: var(--text-secondary); font-size: .8125rem; line-height: 1.5; font-weight: 400; }
  .m-settings-note { margin: 0; padding: 0 16px; color: var(--text-secondary); font-size: .8125rem; line-height: 1.5; }
  .m-settings-list { overflow: hidden; border-radius: var(--radius-md); background: var(--settings-group, var(--bg)); }
  .m-settings-row { position: relative; box-sizing: border-box; width: 100%; min-height: 52px; display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 10px 16px; border: 0; color: var(--text); background: transparent; font: inherit; text-align: left; }
  .m-settings-row + .m-settings-row::before { content: ''; position: absolute; top: 0; left: 16px; right: 0; height: 1px; background: var(--border); z-index: 1; pointer-events: none; }
  .m-settings-row--button, .m-settings-entry { cursor: pointer; }
  .m-settings-row--button:active, .m-settings-entry:active { background: var(--bg-hover); }
  .m-settings-copy { min-width: 0; flex: 1; display: grid; gap: 4px; overflow-wrap: anywhere; }
  .m-settings-copy strong, .m-settings-entry > strong { font-size: 1.0625rem; line-height: 1.4; font-weight: 400; }
  .m-settings-copy span { color: var(--text-secondary); font-size: .8125rem; line-height: 1.5; }
  .m-settings-copy span.error, .danger { color: var(--danger); }
  .m-row-value { flex: 0 1 auto; max-width: 38%; color: var(--text-secondary); font-size: .9375rem; line-height: 1.4; text-align: right; overflow-wrap: anywhere; }
  .m-row-value.action { color: var(--md-primary); }
  .m-row-value.danger { color: var(--danger); }
  .m-settings-entry { gap: 12px; min-height: 54px; }
  .m-settings-entry > strong { flex: 1; min-width: 0; overflow-wrap: anywhere; }
  .m-settings-entry .m-row-value { max-width: 30%; font-size: .8125rem; }
  .m-settings-entry :global(svg) { flex-shrink: 0; }
  .m-settings-entry > :global(svg) { color: var(--text-tertiary); opacity: .55; }
  .m-entry-icon { display: grid; place-items: center; flex: 0 0 30px; height: 30px; color: var(--md-primary); }
  .m-settings-entry + .m-settings-entry::before { left: 58px; }
  .m-text-action { min-height: 36px; padding: 0 14px; border: 0; border-radius: 999px; color: var(--md-primary); background: var(--md-primary-container); font: inherit; font-size: .875rem; font-weight: 500; }
  .m-settings-subhead { position: relative; padding: 16px 16px 6px; color: var(--text-secondary); font-size: .75rem; font-weight: 500; letter-spacing: .02em; }
  .m-settings-subhead::before { content: ''; position: absolute; top: 0; left: 16px; right: 0; height: 1px; background: var(--border); z-index: 1; pointer-events: none; }
  .m-settings-row--wallpaper { flex-wrap: wrap; gap: 10px; }
  .m-settings-row--palette { display: grid; gap: 10px; }

  .m-settings-row--palette .m-settings-copy { display: flex; flex-wrap: wrap; align-items: baseline; gap: 4px 10px; }
  .m-accent-picker { display: flex; justify-content: flex-start; flex-wrap: wrap; gap: 8px; width: 100%; }
  .m-accent-picker button { display: inline-flex; align-items: center; gap: 6px; min-height: 34px; padding: 0 10px 0 7px; border: 1px solid transparent; border-radius: 999px; background: var(--bg-hover); color: var(--text-secondary); font: inherit; font-size: .8125rem; line-height: 1; cursor: pointer; transition: color 140ms ease, border-color 140ms ease, background-color 140ms ease; }
  .m-accent-picker button:hover { color: var(--text); border-color: var(--border); }
  .m-accent-picker button:focus-visible { outline: 2px solid var(--md-primary); outline-offset: 1px; }
  .m-accent-picker button.active { border-color: var(--md-primary); background: var(--md-primary-container); color: var(--text); }
  .m-accent-swatch { flex: none; width: 20px; height: 20px; border-radius: 50%; background: var(--accent-preview); box-shadow: inset 0 0 0 1px rgb(0 0 0 / .12); }
  .m-accent-name { white-space: nowrap; }
  .m-inline-actions { display: flex; flex-wrap: wrap; gap: 8px; margin-left: auto; justify-content: flex-end; }
  .m-file-input { display: none; }
  .m-text-action.muted { background: transparent; color: var(--danger); }
  .m-text-action:disabled { opacity: .48; }
  :global(.m-settings .mobile-setting-select) { min-width: 0; min-height: 44px; max-width: 48%; gap: 4px; padding: 4px 0 4px 8px; border: 0; color: var(--text-secondary); background: transparent; font-size: .9375rem; box-shadow: none; }
  :global(.m-settings .mobile-setting-select span) { white-space: normal; overflow-wrap: anywhere; }
  .m-settings-row--select { padding: 0; }
  .m-settings-row--stacked { align-items: stretch; flex-direction: column; gap: 8px; }
  .m-settings-row--stacked > :global(.setting-select-wrap) { align-self: flex-end; }
  .m-settings-input { box-sizing: border-box; width: 100%; min-height: 44px; padding: 8px 10px; border: 1px solid var(--border); border-radius: var(--radius-sm); color: var(--text); background: var(--bg); font: inherit; font-size: 1rem; }
  .m-settings-input:focus { outline: 2px solid var(--md-primary); }
  .m-api-hint { color: var(--text-secondary); font-size: .8125rem; line-height: 1.5; overflow-wrap: anywhere; }
  .m-logout { min-height: 52px; padding: 12px 16px; border: 0; border-radius: var(--radius-md); display: flex; justify-content: center; align-items: center; gap: 8px; color: var(--danger); background: var(--bg); font: inherit; font-size: 1.0625rem; }
</style>
