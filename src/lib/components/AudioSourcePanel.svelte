<script lang="ts">
  import { onDestroy, untrack } from 'svelte'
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
  let searched = $state(false)
  const actualChoice = $derived(player.manualAudioSource || 'auto')
  const pendingCross = $derived(selected !== null && isCrossSourceFor(player.currentTrack, choice))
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
    searchVersion++; candidates = []; selected = null; searching = false; searched = false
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
    searching = true; searched = true; candidates = []; selected = null; choice = actualChoice; message = ''
    try {
      const result = await searchCrossSources(target, query)
      if (version === searchVersion && currentKey === key) candidates = result
    } catch { if (version === searchVersion) message = '搜索失败，请检查网络或平台登录状态' }
    finally { if (version === searchVersion) searching = false }
  }
  onDestroy(() => { searchVersion++; generation++ })
  function chooseOrdinary(id: string) {
    if (busy || player.loading || fixed) return
    if (id === actualChoice && !(id === 'auto' && binding)) { choice = id; selected = null; return }
    choice = id; selected = null
    void apply(id === 'auto')
  }
  function editKeyword() {
    searchVersion++; searching = false; searched = false
    candidates = []; selected = null; choice = actualChoice
  }
  function formatDuration(ms: number) {
    if (!(ms > 0)) return '时长未知'
    const seconds = Math.round(ms / 1000)
    return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`
  }
  async function apply(clearBinding = false) {
    if (busy || fixed || player.loading) return
    const version = ++generation
    const id = player.id, target = player.currentTrack, requested = choice
    const cross = isCrossSourceFor(target, requested)
    const requestedLevel = level, requestedTitle = selected?.title ?? binding?.title ?? requested, requestedArtist = selected?.artist ?? binding?.artist ?? ''
    busy = true; message = ''
    try {
      const persist = cross ? remember : requested === 'auto' && clearBinding
      const ok = await player.selectAudioSource(requested, requestedLevel, persist)
      if (ok && target && persist) {
        const value: ReturnType<typeof readTrackSourceBinding> = cross ? { choice: requested, quality: requestedLevel, title: requestedTitle, artist: requestedArtist } : null
        saveTrackSourceBinding(target, value)
        if (version === generation && player.id === id) binding = value
      }
      if (version !== generation || player.id !== id) return
      if (ok) { selected = null; message = '已提交切换，等待播放器加载' }
      else { choice = actualChoice; selected = null; message = '音源不可用，保留原播放策略' }
    } catch {
      if (version === generation) { choice = actualChoice; selected = null; message = '切换失败，请重试' }
    } finally { if (version === generation) busy = false }
  }
</script>

<section class="source-panel" aria-label="音源选择">
  {#if onBack}<button class="back" type="button" onclick={onBack}><Icon name="chevron-left" size={16}/> 音源</button>{/if}
  <div class="current"><small>当前策略</small><strong>{options.find(item => item.id === actualChoice)?.title ?? (binding?.choice === actualChoice ? binding?.title : actualChoice.startsWith('bilibili:') ? '哔哩哔哩' : actualChoice.startsWith('netease:') ? '网易云音乐' : '自定义音源')}</strong></div>
  <div class="source-scroll">
    <div class="group" aria-label="可用音源">
      {#each options as option (option.id)}
        <button type="button" class="option" class:selected={!pendingCross && actualChoice === option.id} aria-pressed={!pendingCross && actualChoice === option.id} disabled={busy || player.loading || fixed} onclick={() => chooseOrdinary(option.id)}>
          <span><strong>{option.title}</strong></span>
          {#if actualChoice === option.id}<Icon name="check" size={18}/>{:else}<Icon name="chevron-right" size={16}/>{/if}
        </button>
      {/each}
    </div>
    {#if key && (source === 'bilibili' || biliPreviewAvailable())}
      <div class="group search-group">
        <h3>其他录音</h3>
        {#if binding}
          <button class="option" type="button" class:selected={!pendingCross && actualChoice === binding.choice} disabled={busy || player.loading} onclick={() => { choice = binding!.choice; selected = null; remember = true; void apply() }}><span><strong>{binding.title || binding.choice}</strong><small>已记住 · {binding.artist}</small></span><Icon name={actualChoice === binding.choice ? 'check' : 'chevron-right'} size={18}/></button>
        {/if}
        <div class="match-search"><input aria-label="搜索其他音源" placeholder="歌名 / 歌手" bind:value={keyword} disabled={busy} oninput={editKeyword} onkeydown={(event) => { if (event.key === 'Enter' && !event.isComposing) { event.preventDefault(); void searchMatches() } }} /><button type="button" disabled={busy || !keyword.trim()} onclick={() => void searchMatches()}>{searching ? '搜索中' : '搜索'}</button></div>
        {#if searching}<small role="status">正在查找录音…</small>{:else if searched && !candidates.length}<small>没有找到结果，试试更短的关键词。</small>{/if}
        {#each candidates as candidate (candidate.choice)}
          <button class="option candidate" type="button" class:selected={choice === candidate.choice} aria-pressed={choice === candidate.choice} disabled={busy || player.loading} onclick={() => { selected = candidate; choice = candidate.choice; remember = false }}><span><strong>{candidate.title}</strong><small>{candidate.artist || '未知歌手'} · {formatDuration(candidate.durationMs)} · {candidate.score}% 相似</small></span><Icon name={choice === candidate.choice ? 'check' : 'chevron-right'} size={18}/></button>
        {/each}
      </div>
    {/if}
    {#if !fixed}
      <details class="advanced"><summary>音质设置 · {labels[level] || level}</summary><div class="qualities">
        {#each QUALITY_ORDER as quality}<button type="button" class:selected={level === quality} aria-pressed={level === quality} disabled={busy || player.loading} onclick={() => { level = quality; if (!pendingCross) { choice = actualChoice; void apply() } }}>{labels[quality] || quality}</button>{/each}
      </div></details>
    {:else}<small>本地与 WebDAV 曲目使用原始音频。</small>{/if}
  </div>
  {#if pendingCross || busy || message || (native && player.audioSourceNotice)}
    <footer class="source-actions">
      {#if pendingCross}
        <small>核对录音版本与时长后再切换。</small>
        <label class="remember"><input type="checkbox" bind:checked={remember} disabled={busy}/> 记住这首歌的音源</label>
        <button class="apply" type="button" disabled={busy || player.loading} onclick={() => void apply()}>{busy ? '切换中…' : '使用此音源'}</button>
      {:else if busy}<small role="status">正在切换音源…</small>{/if}
      {#if message}<small role="status">{message}</small>{/if}
      {#if native && player.audioSourceNotice}<small role="status">{player.audioSourceNotice}</small>{/if}
    </footer>
  {/if}
</section>

<style>
  .source-panel { display:flex; flex-direction:column; flex:1; min-height:0; gap:8px; overflow:hidden; }
  .back { display:flex; align-items:center; gap:6px; min-height:40px; color:var(--text-secondary); }
  .current { display:flex; flex:none; align-items:center; justify-content:space-between; gap:8px; padding:8px 3px; border-bottom:1px solid var(--border); }
  .current strong { font-size:13px; font-weight:500; color:var(--accent); overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  small { font-size:12px; color:var(--text-secondary); line-height:1.45; }
  .source-scroll { flex:1; min-height:0; overflow-y:auto; overscroll-behavior:contain; padding:0 2px 6px; }
  .group { display:grid; gap:2px; }
  .search-group { margin-top:14px; }
  h3 { font-size:12px; font-weight:500; color:var(--text-secondary); margin:0 0 5px; }
  .match-search { display:flex; gap:6px; margin-bottom:5px; }
  .match-search input { flex:1; min-width:0; border:1px solid var(--border); border-radius:var(--radius-sm); padding:8px; color:var(--text); background:var(--bg-surface); font-size:14px; }
  .match-search button { padding:8px; color:var(--accent); min-height:40px; }
  .option { display:flex; align-items:center; justify-content:space-between; gap:12px; min-height:44px; padding:8px 10px; border-radius:var(--radius-md); text-align:left; }
  .option > span:first-child { display:grid; gap:3px; min-width:0; }
  .option strong { font-size:14px; font-weight:500; overflow-wrap:anywhere; }
  .option :global(svg) { flex:none; color:var(--text-secondary); }
  .option:hover { background:var(--bg-hover); }
  .option.selected { background:var(--accent-bg); }
  .selected :global(svg) { color:var(--accent); }
  .advanced { margin-top:14px; border-top:1px solid var(--border); padding:6px 0; }
  .advanced summary { cursor:pointer; color:var(--text-secondary); padding:8px 4px; font-size:13px; }
  .qualities { display:flex; flex-wrap:wrap; gap:4px; }
  .qualities button { min-height:34px; padding:6px 10px; border-radius:var(--radius-sm); font-size:12px; }
  .qualities button.selected { background:var(--accent-bg); color:var(--accent); }
  .source-actions { flex:none; display:grid; gap:5px; border-top:1px solid var(--border); padding:8px 2px 3px; }
  .remember { display:flex; align-items:center; gap:8px; min-height:34px; font-size:13px; }
  .apply { min-height:40px; border-radius:var(--radius-md); background:var(--accent); color:#fff; font-weight:700; }
  button:disabled { opacity:.5; }
  button:focus-visible,input:focus-visible { outline:2px solid var(--accent); outline-offset:-2px; }
  :global(html.mobile-runtime) .option { min-height:48px; }
  :global(html.mobile-runtime) .qualities button,:global(html.mobile-runtime) .apply,:global(html.mobile-runtime) .remember,:global(html.mobile-runtime) .match-search button { min-height:44px; }
  :global(html.mobile-runtime) .match-search input { font-size:16px; }
</style>
