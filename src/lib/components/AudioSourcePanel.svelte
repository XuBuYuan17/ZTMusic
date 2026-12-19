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

  let { active = true }: { active?: boolean } = $props()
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
  let binding = $state<ReturnType<typeof readTrackSourceBinding>>(null)
  let searching = $state(false)
  let searched = $state(false)
  const actualChoice = $derived(player.manualAudioSource || 'auto')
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
    searchVersion++; candidates = []; searching = false; searched = false
    binding = readTrackSourceBinding(player.currentTrack)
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
    searching = true; searched = true; candidates = []; choice = actualChoice; message = ''
    try {
      const result = await searchCrossSources(target, query)
      if (version === searchVersion && currentKey === key) candidates = result
    } catch { if (version === searchVersion) message = '搜索失败，请检查网络或平台登录状态' }
    finally { if (version === searchVersion) searching = false }
  }
  onDestroy(() => { searchVersion++; generation++ })
  function chooseOrdinary(id: string) {
    if (busy || player.loading || fixed) return
    if (id === actualChoice && !(id === 'auto' && binding)) { choice = id; return }
    choice = id
    void apply(id === 'auto')
  }
  function editKeyword() {
    searchVersion++; searching = false; searched = false
    candidates = []; choice = actualChoice
  }
  function formatDuration(ms: number) {
    if (!(ms > 0)) return '时长未知'
    const seconds = Math.round(ms / 1000)
    return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`
  }
  async function apply(clearBinding = false, meta?: { title: string; artist: string }) {
    if (busy || fixed || player.loading) return
    const version = ++generation
    const id = player.id, target = player.currentTrack, requested = choice
    const cross = isCrossSourceFor(target, requested)
    const requestedLevel = level, requestedTitle = meta?.title ?? binding?.title ?? requested, requestedArtist = meta?.artist ?? binding?.artist ?? ''
    busy = true; message = ''
    try {
      const persist = cross ? true : requested === 'auto' && clearBinding
      const ok = await player.selectAudioSource(requested, requestedLevel, persist)
      if (ok && target && persist) {
        const value: ReturnType<typeof readTrackSourceBinding> = cross ? { choice: requested, quality: requestedLevel, title: requestedTitle, artist: requestedArtist } : null
        saveTrackSourceBinding(target, value)
        if (version === generation && player.id === id) binding = value
      }
      if (version !== generation || player.id !== id) return
      if (ok) message = '已切换音源'
      else { choice = actualChoice; message = '音源不可用，未保存本次选择' }
    } catch {
      if (version === generation) { choice = actualChoice; message = '切换失败，请重试' }
    } finally { if (version === generation) busy = false }
  }
  function chooseBinding(): void {
    if (!binding || busy || player.loading) return
    choice = binding.choice
    void apply(false, { title: binding.title || binding.choice, artist: binding.artist || '' })
  }
  function chooseCandidate(candidate: CrossCandidate): void {
    if (busy || player.loading) return
    choice = candidate.choice
    void apply(false, { title: candidate.title, artist: candidate.artist || '' })
  }
  function chooseQuality(quality: string): void {
    if (busy || player.loading) return
    level = quality
    choice = actualChoice
    void apply(false)
  }
</script>

<section class="source-panel" aria-label="音源选择">
  <div class="source-scroll">
    <section class="group" aria-label="可用音源">
      <h3>播放音源</h3>
      {#each options as option (option.id)}
        <button type="button" class="option" class:selected={busy === false && actualChoice === option.id} aria-pressed={actualChoice === option.id} disabled={busy || player.loading || fixed} onclick={() => chooseOrdinary(option.id)}>
          <span><strong>{option.title}</strong>{#if option.note}<small>{option.note}</small>{/if}</span>
          {#if !busy && actualChoice === option.id}<Icon name="check" size={18}/>{/if}
        </button>
      {/each}
    </section>
    {#if key && (source === 'bilibili' || biliPreviewAvailable())}
      <section class="group search-group">
        <h3>其他录音</h3>
        {#if binding}
          <button class="option" type="button" class:selected={!busy && actualChoice === binding.choice} aria-pressed={actualChoice === binding.choice} disabled={busy || player.loading} onclick={chooseBinding}>
            <span><strong>{binding.title || binding.choice}</strong><small>已记住 · {binding.artist || '点击即可切换'}</small></span>
            {#if !busy && actualChoice === binding.choice}<Icon name="check" size={18}/>{/if}
          </button>
        {/if}
        <div class="match-search">
          <Icon name="search" size={15} strokeWidth={1.8} />
          <input aria-label="搜索其他音源" placeholder="歌名 / 歌手" bind:value={keyword} disabled={busy} oninput={editKeyword} onkeydown={(event) => { if (event.key === 'Enter' && !event.isComposing) { event.preventDefault(); void searchMatches() } }} />
          <button type="button" disabled={busy || !keyword.trim()} onclick={() => void searchMatches()}>{searching ? '…' : '搜索'}</button>
        </div>
        {#if searching}<p class="hint" role="status">正在查找录音…</p>{:else if searched && !candidates.length}<p class="hint">没有找到结果，试试更短的关键词。</p>{/if}
        {#each candidates as candidate (candidate.choice)}
          <button class="option candidate" type="button" class:selected={!busy && actualChoice === candidate.choice} aria-pressed={actualChoice === candidate.choice} disabled={busy || player.loading} onclick={() => chooseCandidate(candidate)}>
            <span><strong>{candidate.title}</strong><small>{candidate.artist || '未知歌手'} · {formatDuration(candidate.durationMs)} · {candidate.score}% 相似</small></span>
            {#if !busy && actualChoice === candidate.choice}<Icon name="check" size={18}/>{/if}
          </button>
        {/each}
      </section>
    {/if}
    {#if !fixed}
      <section class="group quality-group" aria-label="音质">
        <h3>音质</h3>
        <div class="qualities">
          {#each QUALITY_ORDER as quality}<button type="button" class:selected={level === quality} aria-pressed={level === quality} disabled={busy || player.loading} onclick={() => chooseQuality(quality)}>{labels[quality] || quality}</button>{/each}
        </div>
      </section>
    {:else}<p class="hint">本地与 WebDAV 曲目使用原始音频。</p>{/if}
  </div>
  {#if busy || message || (native && player.audioSourceNotice)}
    <footer class="source-actions">
      {#if busy}<small role="status">正在切换音源…</small>{/if}
      {#if message}<small role="status" class:error={message.includes('失败') || message.includes('不可用')}>{message}</small>{/if}
      {#if native && player.audioSourceNotice}<small role="status">{player.audioSourceNotice}</small>{/if}
    </footer>
  {/if}
</section>

<style>
  .source-panel { display: flex; flex-direction: column; flex: 1 1 auto; min-height: 0; gap: 0; overflow: hidden; }
  small { font-size: 12px; color: rgba(255, 255, 255, .46); line-height: 1.4; }
  .source-scroll {
    flex: 1 1 auto;
    min-height: 0;
    overflow-y: auto;
    overscroll-behavior: contain;
    padding: 4px 16px 16px;
    display: grid;
    gap: 16px;
    align-content: start;
  }
  .group { display: grid; gap: 2px; }
  h3 { margin: 6px 4px 4px; font-size: 12px; font-weight: 500; letter-spacing: .02em; color: rgba(255, 255, 255, .46); }

  .match-search {
    display: flex;
    align-items: center;
    gap: 8px;
    min-height: 40px;
    margin: 4px 0 4px;
    padding: 0 6px 0 12px;
    border-radius: var(--radius-md);
    background: rgba(255, 255, 255, .08);
    color: rgba(255, 255, 255, .48);
  }
  .match-search > :global(svg) { flex: none; color: rgba(255, 255, 255, .48); }
  .match-search input {
    flex: 1;
    min-width: 0;
    height: 38px;
    padding: 0;
    border: 0;
    outline: 0;
    background: transparent;
    color: #fff;
    font: inherit;
    font-size: 13.5px;
  }
  .match-search input::placeholder { color: rgba(255, 255, 255, .38); }
  .match-search button {
    flex: none;
    min-height: 28px;
    padding: 0 10px;
    border: 0;
    border-radius: var(--radius-sm);
    background: rgba(255, 255, 255, .12);
    color: rgba(255, 255, 255, .86);
    font: inherit;
    font-size: 12px;
    font-weight: 500;
    cursor: pointer;
    transition: background-color .16s ease, color .16s ease;
  }
  .match-search button:hover:not(:disabled) { background: rgba(255, 255, 255, .2); color: #fff; }

  .hint { margin: 0; padding: 8px 4px; color: rgba(255, 255, 255, .42); font-size: 12px; }

  .option {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    width: 100%;
    min-height: 50px;
    padding: 9px 10px;
    border: 0;
    border-radius: var(--radius-md);
    background: transparent;
    text-align: left;
    cursor: pointer;
    transition: background-color .16s ease;
  }
  .option > span:first-child { display: grid; gap: 3px; min-width: 0; }
  .option strong { color: rgba(255, 255, 255, .92); font-size: 14px; line-height: 1.35; font-weight: 500; overflow-wrap: anywhere; }
  .option small { color: rgba(255, 255, 255, .42); }
  .option :global(svg) { flex: none; color: var(--accent, #ff3b30); }
  .option:hover:not(:disabled) { background: rgba(255, 255, 255, .08); }
  .option.selected { background: rgba(255, 255, 255, .08); }

  .qualities { display: flex; flex-wrap: wrap; gap: 6px; padding: 0 4px; }
  .qualities button {
    min-height: 32px;
    padding: 0 12px;
    border: 0;
    border-radius: 999px;
    background: rgba(255, 255, 255, .08);
    color: rgba(255, 255, 255, .64);
    font: inherit;
    font-size: 12px;
    cursor: pointer;
    transition: background-color .16s ease, color .16s ease;
  }
  .qualities button:hover:not(:disabled) { color: #fff; }
  .qualities button.selected { background: rgba(255, 255, 255, .2); color: #fff; font-weight: 500; }

  .source-actions { flex: none; display: grid; gap: 4px; border-top: 1px solid rgba(255, 255, 255, .1); padding: 8px 16px 12px; }
  .source-actions small { color: rgba(255, 255, 255, .52); }
  .source-actions small.error { color: #ff8a80; }

  button:disabled { opacity: .45; cursor: default; }
  button:focus-visible, input:focus-visible { outline: 2px solid rgba(255, 255, 255, .62); outline-offset: -2px; }
  .match-search:focus-within { box-shadow: inset 0 0 0 1px rgba(255, 255, 255, .22); }

  :global(html.mobile-runtime) .option { min-height: 54px; }
  :global(html.mobile-runtime) .qualities button { min-height: 40px; }
  :global(html.mobile-runtime) .match-search { min-height: 44px; }
  :global(html.mobile-runtime) .match-search input { font-size: 16px; height: 42px; }
  :global(html.mobile-runtime) .match-search button { min-height: 34px; }

  @media (prefers-reduced-motion: reduce) {
    .match-search button, .option, .qualities button { transition: none; }
  }
</style>
