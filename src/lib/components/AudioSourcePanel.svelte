<script lang="ts">
  import { untrack } from 'svelte'
  import { player } from '../stores/player.svelte.ts'
  import { QUALITY_ORDER } from '../utils/constants.ts'
  import { QUALITY_LABELS } from '../player/quality.ts'
  import { listSourcePlugins } from '../player/source-plugins.ts'
  import { loadLxSources } from '../player/lx-sources.ts'
  import { isAndroidRuntime, isTauriRuntime } from '../utils/runtime.ts'
  import { getBooleanSetting } from '../utils/settings.ts'
  import Icon from './ui/Icon.svelte'

  let { active = true, onBack }: { active?: boolean; onBack?: () => void } = $props()
  const labels: Record<string, string> = QUALITY_LABELS
  const native = isAndroidRuntime()
  let choice = $state('auto')
  let level = $state<string>('standard')
  let busy = $state(false)
  let message = $state('')
  let plugins = $state<ReturnType<typeof listSourcePlugins>>([])
  let lxName = $state('')
  const source = $derived(player.currentTrack?.source ?? 'online')
  const fixed = $derived(['bilibili', 'local', 'webdav'].includes(source))
  const original = $derived(source === 'bilibili' ? '哔哩哔哩' : source === 'local' ? '本地音乐' : source === 'webdav' ? 'WebDAV' : '网易云音乐')
  const options = $derived([
    { id: 'auto', title: fixed ? original : '自动选择', note: fixed ? '当前曲目的原始来源' : native ? '由 Android 原生播放器解析' : '沿用现有音源解析策略' },
    ...(!fixed ? [{ id: 'netease', title: '网易云音乐', note: '仅请求原始音频，不自动切换其他来源' }] : []),
    ...(!fixed && !native && lxName ? [{ id: 'lx', title: lxName, note: '已启用的 LX 音源' }] : []),
    ...(!fixed ? plugins.map(p => ({ id: 'plugin:' + p.id, title: p.name, note: '已启用的自定义音源' })) : []),
  ])
  let generation = 0
  $effect(() => {
    if (!active) { generation++; return }
    void player.id
    choice = untrack(() => player.manualAudioSource)
    level = untrack(() => player.preferredLevel)
    message = ''
    busy = false
    generation++
    plugins = listSourcePlugins().filter(p => p.enabled)
    lxName = ''
    if (!isTauriRuntime() && getBooleanSetting('lx_sources_enabled', 'false')) {
      try { const cfg = loadLxSources(); if (cfg.sources.some(s => s.enabled && s.id === cfg.selectedId)) lxName = 'LX 自定义音源' } catch { /* invalid settings: do not offer */ }
    }
  })
  async function apply() {
    if (busy || fixed || player.loading) return
    const version = ++generation
    const id = player.id
    busy = true; message = ''
    try {
      const ok = await player.selectAudioSource(choice, level)
      if (version === generation && player.id === id) message = ok ? '已提交切换，等待播放器加载' : '未能解析所选音源，保留原播放策略'
    } catch {
      if (version === generation) message = '切换失败，请重试'
    } finally { if (version === generation) busy = false }
  }
</script>

<section class="source-panel" aria-label="音源选择">
  {#if onBack}<button class="back" type="button" onclick={onBack}><Icon name="chevron-left" size={16} /> 音源与音质</button>{/if}
  <div class="track"><span class="eyebrow">当前曲目</span><strong>{player.title || '未播放'}</strong><small>{player.artist || original} · {original}</small></div>
  <div class="group"><span class="eyebrow">播放策略</span>
    {#each options as option (option.id)}
      <button type="button" class="option" class:selected={choice === option.id} aria-pressed={choice === option.id} disabled={busy} onclick={() => { choice = option.id; message = '' }}>
        <span><strong>{option.title}</strong><small>{option.note}</small></span><span class="radio" aria-hidden="true"></span>
      </button>
    {/each}
  </div>
  {#if !fixed}
    <div class="group"><span class="eyebrow">偏好音质</span><div class="qualities">
      {#each QUALITY_ORDER as quality}<button type="button" class:selected={level === quality} aria-pressed={level === quality} disabled={busy} onclick={() => level = quality}>{labels[quality] || quality}</button>{/each}
    </div></div>
  {/if}
  {#if native && !fixed}<small>由 Media3 接管播放；外部音源仅在当前曲目会话内生效。</small>{/if}
  {#if native && player.audioSourceNotice}<small role="status">{player.audioSourceNotice}</small>{/if}
  {#if fixed}<small>当前曲目仅支持原始音源，跨平台录音匹配尚未接入。</small>
  {:else}<button class="apply" type="button" disabled={busy || player.loading || !player.id} onclick={() => void apply()}>{busy ? '正在解析…' : '应用音源'}</button>{/if}
  {#if message}<small role="status">{message}</small>{/if}
</section>

<style>
  .source-panel { display: grid; gap: 12px; padding: 8px 16px 16px; overflow-y: auto; min-height: 0; overscroll-behavior: contain; }
  .back { display:flex; align-items:center; gap:6px; text-align:left; color:var(--text-secondary); padding:6px 0; }
  .track { display:grid; gap:4px; padding:12px 0; border-bottom:1px solid var(--border); min-width:0; }
  .track strong { font-size:16px; overflow-wrap:anywhere; }
  .eyebrow { font-size:11px; color:var(--text-tertiary); font-weight:500; letter-spacing:.04em; }
  small { font-size:12px; color:var(--text-secondary); line-height:1.45; }
  .group { display:grid; gap:6px; }
  .option { display:flex; align-items:center; justify-content:space-between; gap:12px; min-height:52px; padding:10px 12px; border:1px solid var(--border); border-radius:var(--radius-md); text-align:left; }
  .option > span:first-child { display:grid; gap:3px; min-width:0; }
  .option strong { font-size:14px; font-weight:500; overflow-wrap:anywhere; }
  .radio { flex:none; width:16px; height:16px; border:1px solid var(--text-tertiary); border-radius:50%; }
  .selected { background:var(--accent-bg); border-color:var(--accent)!important; }
  .selected .radio { border:5px solid var(--accent); }
  .qualities { display:flex; flex-wrap:wrap; gap:6px; }
  .qualities button { min-height:34px; padding:6px 10px; border:1px solid var(--border); border-radius:var(--radius-sm); font-size:12px; }
  .apply { min-height:40px; border-radius:var(--radius-md); background:var(--accent); color:#fff; font-weight:700; }
  button:disabled { opacity:.5; }
  button:focus-visible { outline:2px solid var(--accent); outline-offset:2px; }
  :global(html.mobile-runtime) .option { min-height:60px; }
  :global(html.mobile-runtime) .qualities button, :global(html.mobile-runtime) .apply { min-height:44px; }
</style>
