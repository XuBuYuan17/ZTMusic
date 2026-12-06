<script lang="ts">
  import { onDestroy, untrack } from 'svelte'
  import type { useLyrics } from '../composables/useLyrics.svelte.ts'
  import { LYRIC_SOURCE_LABELS, type LyricCandidate } from '../services/lyrics/lyrics-types.ts'
  import { searchLyricCandidates, type LyricSourceFilter } from '../services/lyrics/resolver.ts'
  import { bilibiliDetail, bilibiliSubtitleCandidates } from '../services/lyrics/bilibili-cc.ts'
  import Icon from './ui/Icon.svelte'

  let {
    lyricState,
    active = true,
    onToast,
    onBack,
  }: {
    lyricState: ReturnType<typeof useLyrics>
    active?: boolean
    onToast?: (message: string) => void
    onBack?: () => void
  } = $props()

  const FILTERS: Array<{ value: LyricSourceFilter; label: string }> = [
    { value: 'all', label: '全部' },
    { value: 'netease', label: '网易云' },
    { value: 'lrclib', label: 'LRCLIB' },
  ]

  let filter = $state<LyricSourceFilter>('all')
  let keyword = $state('')
  let candidates = $state<LyricCandidate[]>([])
  let subtitles = $state<LyricCandidate[]>([])
  let searching = $state(false)
  let subtitleState = $state<'idle' | 'loading' | 'empty' | 'error'>('idle')
  let selected = $state<LyricCandidate | null>(null)
  let preview = $state<Array<{ time: number; text: string }>>([])
  let busy = $state(false)
  let localMessage = $state('')
  let messageTimer: ReturnType<typeof setTimeout> | undefined
  let generation = 0
  let previewGeneration = 0
  let previewStatus = $state<'idle' | 'loading' | 'error'>('idle')
  let subtitleGeneration = 0

  const track = $derived(lyricState.track)
  // Media3 refreshes track objects on every snapshot; only a new canonical key may reset the draft.
  const trackKey = $derived(track ? track.source + ':' + String(track.id) : '')
  let initializedKey: string | null = null
  const isBilibili = $derived(track?.source === 'bilibili')

  function formatTime(seconds: number): string {
    if (!(seconds > 0)) return '--:--'
    const total = Math.round(seconds)
    return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, '0')}`
  }

  /** 面板自己的提示：移动端弹在二级面板里，PC 端同时让菜单底部那行也显示 */
  function toast(message: string): void {
    localMessage = message
    clearTimeout(messageTimer)
    messageTimer = setTimeout(() => { if (localMessage === message) localMessage = '' }, 2000)
    onToast?.(message)
  }

  function merge(batch: LyricCandidate[]): void {
    const seen = new Set(candidates.map(item => `${item.source}:${item.key}`))
    const added = batch.filter(item => !seen.has(`${item.source}:${item.key}`))
    if (!added.length) return
    candidates = [...candidates, ...added].sort((a, b) => b.confidence - a.confidence)
  }

  async function runSearch(): Promise<void> {
    if (!track) return
    const query = keyword.trim()
    const version = ++generation
    previewGeneration++
    const target = track
    searching = true
    candidates = []
    selected = null
    preview = []
    previewStatus = 'idle'
    if (!query) { searching = false; return }
    try {
      await searchLyricCandidates(target, query, filter, batch => { if (version === generation) merge(batch) })
    } catch (error) {
      if (version === generation) toast(error instanceof Error ? error.message : '搜索歌词失败')
    } finally {
      if (version === generation) searching = false
    }
  }

  async function loadSubtitles(): Promise<void> {
    if (!track || !isBilibili) return
    const target = track, version = ++subtitleGeneration
    subtitleState = 'loading'
    subtitles = []
    try {
      const detail = await bilibiliDetail(String(target.id))
      const list = await bilibiliSubtitleCandidates(String(target.id), detail.cid)
      if (version !== subtitleGeneration || !active || track?.id !== target.id || track?.source !== target.source) return
      subtitles = list
      subtitleState = list.length ? 'idle' : 'empty'
    } catch {
      if (version === subtitleGeneration && active && track?.id === target.id && track?.source === target.source) subtitleState = 'error'
    }
  }

  async function choose(candidate: LyricCandidate): Promise<void> {
    const version = ++previewGeneration
    selected = candidate
    previewStatus = 'idle'
    preview = candidate.lines.slice(0, 12).map(line => ({ time: Number(line.time), text: line.text }))
    if (candidate.lines.length || !candidate.fetchLines) return
    previewStatus = 'loading'
    try {
      const lines = await candidate.fetchLines()
      if (version !== previewGeneration) return
      previewStatus = 'idle'
      preview = lines.slice(0, 12).map(line => ({ time: Number(line.time), text: line.text }))
    } catch {
      if (version === previewGeneration) { preview = []; previewStatus = 'error' }
    }
  }

  async function apply(): Promise<void> {
    if (!selected || busy) return
    busy = true
    const candidate = selected
    const version = previewGeneration
    try {
      await lyricState.adopt(candidate)
      if (version !== previewGeneration) return
      toast(`已应用：${LYRIC_SOURCE_LABELS[candidate.source]}`)
      selected = null
      preview = []
    } catch (error) {
      if (version === previewGeneration) toast(error instanceof Error ? error.message : '应用歌词失败')
    } finally {
      if (version === previewGeneration) busy = false
    }
  }

  async function reset(): Promise<void> {
    const version = generation
    busy = true
    try {
      await lyricState.reset()
      if (version === generation) toast('已恢复自动匹配')
    } catch (error) {
      if (version === generation) toast(error instanceof Error ? error.message : '恢复失败')
    } finally {
      if (version === generation) busy = false
    }
  }

  async function importFile(event: Event): Promise<void> {
    const element = event.currentTarget as HTMLInputElement
    const file = element.files?.[0]
    if (!file) return
    if (file.size > 512 * 1024) { toast('歌词文件过大'); return }
    const version = generation, target = trackKey
    busy = true
    try {
      const content = await file.text()
      if (version !== generation || target !== trackKey) return
      await lyricState.importText(content)
      if (version === generation) toast('已导入本地歌词')
    } catch (error) {
      if (version === generation) toast(error instanceof Error ? error.message : '导入失败')
    } finally {
      if (version === generation) busy = false
      element.value = ''
    }
  }

  onDestroy(() => { generation++; previewGeneration++; subtitleGeneration++; clearTimeout(messageTimer) })

  $effect(() => {
    const key = trackKey
    const enabled = active
    untrack(() => {
      if (enabled && key && initializedKey === key) return
      generation++; previewGeneration++; subtitleGeneration++
      candidates = []; subtitles = []; selected = null; preview = []
      searching = false; busy = false; subtitleState = 'idle'; previewStatus = 'idle'
      if (!enabled || !key) return
      initializedKey = key
      keyword = [track?.title ?? '', track?.artist ?? ''].filter(Boolean).join(' ')
      void runSearch()
      void loadSubtitles()
    })
    // No cleanup on same-ID metadata changes; generations are invalidated only by actual changes.
    if (!enabled || !key) initializedKey = null
  })
</script>

{#snippet candidateRow(item: LyricCandidate, subtitle = false)}
  <button class="lyric-panel__row" type="button" class:selected={selected?.key === item.key && selected?.source === item.source} aria-pressed={selected?.key === item.key && selected?.source === item.source} disabled={busy} onclick={() => void choose(item)}>
    <span class="lyric-panel__item"><span class="lyric-panel__title">{item.title}</span>
      <span class="lyric-panel__meta">{subtitle ? (item.source === 'bili-cc' ? '人工字幕' : 'AI 字幕') + ' · ' + item.lines.length + ' 行' : (item.artist || '未知歌手') + ' · ' + formatTime(item.duration) + ' · ' + LYRIC_SOURCE_LABELS[item.source] + (item.hasWordSync ? ' · 逐字' : '') + (item.confidence >= 0.85 ? ' · 高匹配' : ' · 核对版本')}</span>
    </span><Icon name={selected?.key === item.key && selected?.source === item.source ? 'check' : 'chevron-right'} size={18}/>
  </button>
  {#if selected?.key === item.key && selected?.source === item.source}
    <section class="lyric-panel__preview" aria-label="歌词预览">
      <h4>歌词预览</h4>
      {#if preview.length}
        {#each preview as line, index (index)}
          <p><span>{formatTime(line.time)}</span>{line.text}</p>
        {/each}
      {:else}
        <p class="lyric-panel__hint">{previewStatus === 'loading' ? '正在读取歌词…' : previewStatus === 'error' ? '读取失败，点击候选重试' : '这首没有歌词'}</p>
      {/if}
    </section>
  {/if}
{/snippet}

<div class="lyric-panel">
  {#if onBack}<button class="lyric-panel__back" type="button" onclick={onBack}><Icon name="chevron-left" size={16}/> 词源</button>{/if}
  <div class="lyric-panel__status">
    <span>当前词源</span><strong>{lyricState.sourceLabel || '无歌词'}{lyricState.manual ? ' · 手动' : ''}</strong>
  </div>
  <div class="lyric-panel__search">
    <input bind:value={keyword} type="search" placeholder="歌名 / 歌手" aria-label="搜索歌词" disabled={busy}
      oninput={() => { generation++; previewGeneration++; searching = false; candidates = []; selected = null; preview = []; previewStatus = 'idle' }}
      onkeydown={(event) => { if (event.key === 'Enter' && !event.isComposing) { event.preventDefault(); void runSearch() } }} />
    <button type="button" disabled={busy || !keyword.trim()} onclick={() => void runSearch()}>{searching ? '搜索中' : '搜索'}</button>
  </div>
  <div class="lyric-panel__filters" role="group" aria-label="歌词来源">
    {#each FILTERS as item (item.value)}
      <button type="button" class:active={filter === item.value} aria-pressed={filter === item.value} disabled={busy} onclick={() => { filter = item.value; void runSearch() }}>{item.label}</button>
    {/each}
  </div>

  <div class="lyric-scroll">
    <section class="lyric-panel__section" aria-label="歌词候选">
      <h4>歌词候选</h4>
      {#if searching && !candidates.length}
        <p class="lyric-panel__hint">正在匹配…</p>
      {:else if !candidates.length}
        <p class="lyric-panel__hint">{keyword.trim() ? '没有匹配到歌词，可以修改关键词。' : '输入歌名或歌手开始搜索。'}</p>
      {:else}
        {#each candidates as item (`${item.source}:${item.key}`)}{@render candidateRow(item)}{/each}
      {/if}
    </section>
    {#if isBilibili}
      <section class="lyric-panel__section subtitles" aria-label="当前视频字幕">
        <h4>当前视频字幕</h4>
        {#if subtitleState === 'loading'}<p class="lyric-panel__hint">正在读取字幕…</p>
        {:else if subtitleState === 'empty'}<p class="lyric-panel__hint">这个视频没有可用字幕</p>
        {:else if subtitleState === 'error'}<p class="lyric-panel__hint">字幕读取失败，请检查 B 站登录状态。</p>
        {:else}{#each subtitles as item (item.key)}{@render candidateRow(item, true)}{/each}{/if}
      </section>
    {/if}
    <details class="lyric-panel__calibration">
      <summary>歌词设置 · 偏移 {lyricState.offset > 0 ? '+' : ''}{lyricState.offset.toFixed(1)}s</summary>
      <div class="lyric-panel__offsets" role="group" aria-label="时间轴校准">
        {#each [-0.5, -0.1, 0, 0.1, 0.5] as delta}
          <button type="button" disabled={busy} onclick={() => void lyricState.setOffset(delta === 0 ? 0 : lyricState.offset + delta)}>{delta === 0 ? '重置' : (delta > 0 ? '+' : '') + delta + 's'}</button>
        {/each}
      </div>
      <div class="lyric-panel__footer">
        <label class="lyric-panel__import"><input type="file" accept=".lrc,.txt,text/plain" disabled={busy} onchange={importFile}/><span>导入本地歌词</span></label>
        <button type="button" disabled={busy} onclick={() => void reset()}>恢复自动匹配</button>
      </div>
    </details>
  </div>
  {#if selected || localMessage}
    <footer class="lyric-actions">
      {#if selected}
        <span class="lyric-panel__meta">{selected.title} · {LYRIC_SOURCE_LABELS[selected.source]}</span>
        <button class="lyric-panel__apply" type="button" disabled={busy || !preview.length} onclick={() => void apply()}>{busy ? '应用中…' : '使用此歌词'}</button>
      {/if}
      {#if localMessage}<p class="lyric-panel__message" aria-live="polite">{localMessage}</p>{/if}
    </footer>
  {/if}
</div>

<style>
  .lyric-panel { display:flex; flex-direction:column; flex:1; gap:8px; min-width:0; min-height:0; overflow:hidden; }
  .lyric-panel__back { display:flex; align-items:center; gap:6px; min-height:40px; color:var(--text-secondary); }
  .lyric-panel__status { display:flex; justify-content:space-between; align-items:center; gap:8px; padding:8px 3px; border-bottom:1px solid var(--border); color:var(--text-secondary); font-size:12px; flex:none; }
  .lyric-panel__status strong { color:var(--accent); font-weight:500; font-size:13px; }
  .lyric-panel__search { display:flex; gap:6px; flex:none; }
  .lyric-panel__search input { flex:1; min-width:0; min-height:38px; padding:0 10px; border:1px solid var(--border); border-radius:var(--radius-sm); background:var(--bg-surface); color:var(--text); font-size:14px; }
  .lyric-panel__search input:focus-visible { outline:2px solid var(--accent); outline-offset:-2px; }
  .lyric-panel__search button { min-height:38px; padding:0 10px; color:var(--accent); font-size:13px; font-weight:700; }
  .lyric-panel__filters { display:flex; gap:5px; flex:none; }
  .lyric-panel__filters button { min-height:30px; padding:0 12px; border-radius:var(--radius-sm); color:var(--text-secondary); font-size:12px; }
  .lyric-panel__filters button.active { background:var(--accent-bg); color:var(--accent); font-weight:700; }
  .lyric-scroll { flex:1; min-height:0; overflow-y:auto; overscroll-behavior:contain; padding:0 2px 6px; }
  .lyric-panel__section { display:grid; gap:3px; }
  .lyric-panel__section h4 { margin:6px 2px; color:var(--text-secondary); font-size:12px; font-weight:500; }
  .subtitles { margin-top:14px; }
  .lyric-panel__row { display:flex; align-items:center; justify-content:space-between; gap:10px; width:100%; min-height:44px; padding:8px 10px; border-radius:var(--radius-md); text-align:left; }
  .lyric-panel__item { display:grid; gap:3px; min-width:0; }
  .lyric-panel__row :global(svg) { flex:none; color:var(--text-secondary); }
  .lyric-panel__row:hover { background:var(--bg-hover); }
  .lyric-panel__row.selected { background:var(--accent-bg); }
  .lyric-panel__row.selected :global(svg) { color:var(--accent); }
  .lyric-panel__title { color:var(--text); font-size:14px; font-weight:500; overflow-wrap:anywhere; }
  .lyric-panel__meta { color:var(--text-tertiary); font-size:12px; overflow-wrap:anywhere; }
  .lyric-panel__hint { margin:0; padding:6px 3px; color:var(--text-tertiary); font-size:12px; }
  .lyric-panel__preview { display:grid; gap:5px; padding:10px 12px; margin:0 3px 5px; border-left:2px solid var(--accent); background:var(--bg-hover); border-radius:var(--radius-sm); }
  .lyric-panel__preview h4 { margin:0 0 4px; color:var(--text-secondary); font-size:12px; font-weight:500; }
  .lyric-panel__preview p { display:flex; gap:8px; margin:0; color:var(--text-secondary); font-size:13px; overflow-wrap:anywhere; line-height:1.5; }
  .lyric-panel__preview p span { flex:none; color:var(--text-tertiary); font-variant-numeric:tabular-nums; }
  .lyric-panel__calibration { margin-top:14px; border-top:1px solid var(--border); padding:6px 0; }
  .lyric-panel__calibration summary { cursor:pointer; color:var(--text-secondary); font-size:13px; padding:8px 4px; }
  .lyric-panel__offsets { display:grid; grid-template-columns:repeat(5,minmax(0,1fr)); gap:4px; }
  .lyric-panel__offsets button { min-height:34px; border-radius:var(--radius-sm); background:var(--bg-hover); color:var(--text-secondary); font-size:12px; font-variant-numeric:tabular-nums; }
  .lyric-panel__footer { display:flex; flex-wrap:wrap; gap:6px; padding-top:8px; }
  .lyric-panel__footer button,.lyric-panel__import span { min-height:34px; display:inline-flex; align-items:center; padding:0 10px; border-radius:var(--radius-sm); color:var(--text-secondary); font-size:12px; }
  .lyric-panel__footer button:hover,.lyric-panel__import:hover span { background:var(--bg-hover); }
  .lyric-panel__import { display:inline-flex; cursor:pointer; }
  .lyric-panel__import input { position:absolute; width:1px; height:1px; opacity:0; pointer-events:none; }
  .lyric-panel__import input:focus-visible + span { outline:2px solid var(--accent); }
  .lyric-actions { flex:none; display:grid; gap:5px; border-top:1px solid var(--border); padding:8px 2px 3px; }
  .lyric-panel__apply { min-height:40px; border-radius:var(--radius-md); background:var(--accent); color:#fff; font-size:14px; font-weight:700; }
  button:disabled { opacity:.55; }
  .lyric-panel__message { margin:0; color:var(--accent); font-size:12px; }
  :global(html.mobile-runtime) .lyric-panel__search input { font-size:16px; min-height:44px; }
  :global(html.mobile-runtime) .lyric-panel__search button,:global(html.mobile-runtime) .lyric-panel__filters button,:global(html.mobile-runtime) .lyric-panel__apply,:global(html.mobile-runtime) .lyric-panel__offsets button,:global(html.mobile-runtime) .lyric-panel__footer button,:global(html.mobile-runtime) .lyric-panel__import span { min-height:44px; }
  :global(html.mobile-runtime) .lyric-panel__row { min-height:48px; }
</style>
