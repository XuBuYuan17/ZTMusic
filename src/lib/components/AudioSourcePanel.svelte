<script lang="ts">
  import { untrack } from 'svelte'
  import { searchCrossSources, biliPreviewAvailable, type CrossCandidate } from '../player/cross-source.ts'
  import { readTrackSourceBinding, saveTrackSourceBinding, isCrossSourceFor, trackSourceKey } from '../player/track-source-binding.ts'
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
  const fixed = $derived(['local', 'webdav'].includes(source))
  const originalOnly = $derived(fixed || source === 'bilibili')
  const key = $derived(trackSourceKey(player.currentTrack))
  let initializedKey: string | null = null
  let keyword = $state('')
  let candidates = $state<CrossCandidate[]>([])
  let selected = $state<CrossCandidate | null>(null)
  let binding = $state<ReturnType<typeof readTrackSourceBinding>>(null)
  let remember = $state(false)
  let searching = $state(false)
  let searchVersion = 0
  const original = $derived(source === 'bilibili' ? '哔哩哔哩' : source === 'local' ? '本地音乐' : source === 'webdav' ? 'WebDAV' : '网易云音乐')
  const options = $derived([
    { id: 'auto', title: originalOnly ? original : '自动选择', note: fixed ? '当前曲目的原始来源' : native ? '由 Android 原生播放器解析' : '沿用现有音源解析策略' },
    ...(!originalOnly ? [{ id: 'netease', title: '网易云音乐', note: '仅请求原始音频，不自动切换其他来源' }] : []),
    ...(!originalOnly && !native && lxName ? [{ id: 'lx', title: lxName, note: '已启用的 LX 音源' }] : []),
    ...(!originalOnly ? plugins.map(p => ({ id: 'plugin:' + p.id, title: p.name, note: '已启用的自定义音源' })) : []),
  ])
  let generation = 0
  $effect(() => {
    if (!active) { generation++; searchVersion++; initializedKey = null; return }
    const currentKey = key
    if (initializedKey === currentKey && currentKey) return
    initializedKey = currentKey
    untrack(() => {
    searchVersion++; candidates = []; selected = null; searching = false
    binding = readTrackSourceBinding(player.currentTrack)
    remember = !!binding
    keyword = [player.title, player.artist].filter(Boolean).join(' ')
    choice = player.manualAudioSource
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
  })
  async function searchMatches() {
    const target = player.currentTrack, query = keyword.trim()
    if (!target || !query || !key) return
    const version = ++searchVersion, currentKey = key
    searching = true; candidates = []; selected = null; message = ''
    try {
      const result = await searchCrossSources(target, query)
      if (version === searchVersion && currentKey === key) candidates = result
    } catch { if (version === searchVersion) message = '搜索失败，请检查网络或平台登录状态' }
    finally { if (version === searchVersion) searching = false }
  }
  async function apply() {
    if (busy || fixed || player.loading) return
    const version = ++generation
    const id = player.id, target = player.currentTrack, requested = choice
    const cross = isCrossSourceFor(target, requested)
    busy = true; message = ''
    try {
      const persist = cross ? remember : requested === 'auto'
      const ok = await player.selectAudioSource(requested, level, persist)
      if (version !== generation || player.id !== id) return
      if (ok && target && persist) {
        const value: ReturnType<typeof readTrackSourceBinding> = cross ? { choice: requested, quality: level, title: selected?.title ?? binding?.title ?? requested, artist: selected?.artist ?? binding?.artist ?? '' } : null
        saveTrackSourceBinding(target, value)
        binding = value
      }
      message = ok ? '已提交切换，等待播放器加载' : '未能解析所选音源，保留原播放策略'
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
  {#if key && (source === 'bilibili' || biliPreviewAvailable())}
    <div class="group">
      <span class="eyebrow">匹配{source === 'bilibili' ? '网易云' : 'B 站'}录音</span>
      {#if binding}
        <button class="option" type="button" class:selected={choice === binding.choice} onclick={() => { choice = binding!.choice; selected = null; remember = true }}>已绑定：{binding.title || binding.choice}</button>
      {/if}
      <div class="match-search"><input aria-label="搜索其他音源" placeholder="歌名 / 歌手" bind:value={keyword} oninput={() => { searchVersion++; searching = false; candidates = []; selected = null }} onkeydown={(event) => { if (event.key === 'Enter') void searchMatches() }} /><button type="button" disabled={!keyword.trim()} onclick={() => void searchMatches()}>{searching ? '搜索中' : '搜索'}</button></div>
      {#each candidates as candidate (candidate.choice)}
        <button class="option" type="button" class:selected={choice === candidate.choice} aria-pressed={choice === candidate.choice} disabled={busy} onclick={() => { selected = candidate; choice = candidate.choice; remember = false }}><span><strong>{candidate.title}</strong><small>{candidate.artist || '未知歌手'} · {Math.round(candidate.durationMs / 1000)}s · {candidate.score}% 相似度</small></span><span class="radio" aria-hidden="true"></span></button>
      {/each}
      {#if isCrossSourceFor(player.currentTrack, choice)}
        <small>请核对录音版本、时长与歌词，搜索相似度不代表同一录音。</small>
        <label class="remember"><input type="checkbox" bind:checked={remember} /> 记住这首歌的音源</label>
      {/if}
      {#if binding}<small>选择自动并应用可解除绑定。</small>{/if}
    </div>
  {/if}
  {#if !fixed}
    <div class="group"><span class="eyebrow">偏好音质</span><div class="qualities">
      {#each QUALITY_ORDER as quality}<button type="button" class:selected={level === quality} aria-pressed={level === quality} disabled={busy} onclick={() => level = quality}>{labels[quality] || quality}</button>{/each}
    </div></div>
  {/if}
  {#if native && !fixed}<small>由 Media3 接管播放；跨平台绑定可记住；临时插件地址仅在当前会话生效。</small>{/if}
  {#if native && player.audioSourceNotice}<small role="status">{player.audioSourceNotice}</small>{/if}
  {#if fixed}<small>本地与 WebDAV 曲目保留原始音源。</small>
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
  .match-search { display:flex; gap:6px; }
  .match-search input { flex:1; min-width:0; border:1px solid var(--border); border-radius:var(--radius-sm); padding:8px; }
  .match-search button { padding:8px; color:var(--accent); min-height:44px; }
  .remember { display:flex; align-items:center; gap:8px; min-height:44px; font-size:13px; }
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
