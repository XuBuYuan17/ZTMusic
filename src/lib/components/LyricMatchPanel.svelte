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
  let input: HTMLInputElement | null = $state(null)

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
    const target = track
    subtitleState = 'loading'
    subtitles = []
    try {
      const detail = await bilibiliDetail(String(target.id))
      const list = await bilibiliSubtitleCandidates(String(target.id), detail.cid)
      if (!active || track?.id !== target.id || track?.source !== target.source) return
      subtitles = list
      subtitleState = list.length ? 'idle' : 'empty'
    } catch {
      if (active && track?.id === target.id && track?.source === target.source) subtitleState = 'error'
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
      toast(error instanceof Error ? error.message : '应用歌词失败')
    } finally {
      busy = false
    }
  }

  async function reset(): Promise<void> {
    busy = true
    try {
      await lyricState.reset()
      toast('已恢复自动匹配')
    } finally {
      busy = false
    }
  }

  async function importFile(event: Event): Promise<void> {
    const file = (event.currentTarget as HTMLInputElement).files?.[0]
    if (!file) return
    if (file.size > 512 * 1024) { toast('歌词文件过大'); return }
    busy = true
    try {
      await lyricState.importText(await file.text())
      toast('已导入本地歌词')
    } catch (error) {
      toast(error instanceof Error ? error.message : '导入失败')
    } finally {
      busy = false
      ;(event.currentTarget as HTMLInputElement).value = ''
    }
  }

  onDestroy(() => { generation++; previewGeneration++; clearTimeout(messageTimer) })

  $effect(() => {
    const key = trackKey
    const enabled = active
    untrack(() => {
      if (enabled && key && initializedKey === key) return
      generation++; previewGeneration++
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

<div class="lyric-panel">
  {#if onBack}
    <button class="lyric-panel__back" type="button" onclick={onBack}><Icon name="chevron-left" size={16} /><span>歌词</span></button>
  {/if}

  <div class="lyric-panel__status">
    <span>{lyricState.sourceLabel ? `当前：${lyricState.sourceLabel}` : '当前：无歌词'}{lyricState.manual ? ' · 手动' : ''}</span>
    <span class="lyric-panel__offset">偏移 {lyricState.offset > 0 ? '+' : ''}{lyricState.offset.toFixed(1)}s</span>
  </div>

  <details class="lyric-panel__calibration"><summary>时间轴校准</summary>
  <div class="lyric-panel__offsets" role="group" aria-label="时间轴校准">
    <button type="button" onclick={() => void lyricState.setOffset(lyricState.offset - 0.5)}>-0.5s</button>
    <button type="button" onclick={() => void lyricState.setOffset(lyricState.offset - 0.1)}>-0.1s</button>
    <button type="button" onclick={() => void lyricState.setOffset(0)}>重置</button>
    <button type="button" onclick={() => void lyricState.setOffset(lyricState.offset + 0.1)}>+0.1s</button>
    <button type="button" onclick={() => void lyricState.setOffset(lyricState.offset + 0.5)}>+0.5s</button>
  </div></details>

  <div class="lyric-panel__search">
    <input bind:this={input} bind:value={keyword} type="search" placeholder="歌名 / 歌手" aria-label="搜索歌词"
      oninput={() => { generation++; previewGeneration++; searching = false; candidates = []; selected = null; preview = []; previewStatus = 'idle' }}
      onkeydown={(event) => { if (event.key === 'Enter') { event.preventDefault(); void runSearch() } }} />
    <button type="button" disabled={!keyword.trim()} onclick={() => void runSearch()}>{searching ? '搜索中' : '搜索'}</button>
  </div>

  <div class="lyric-panel__filters" role="group" aria-label="歌词来源">
    {#each FILTERS as item (item.value)}
      <button type="button" class:active={filter === item.value} aria-pressed={filter === item.value}
        onclick={() => { filter = item.value; void runSearch() }}>{item.label}</button>
    {/each}
  </div>

  {#if isBilibili}
    <section class="lyric-panel__section" aria-label="当前视频字幕">
      <h4>当前视频字幕</h4>
      {#if subtitleState === 'loading'}
        <p class="lyric-panel__hint">正在读取字幕…</p>
      {:else if subtitleState === 'empty'}
        <p class="lyric-panel__hint">这个视频没有可用字幕</p>
      {:else if subtitleState === 'error'}
        <p class="lyric-panel__hint">字幕读取失败（需要登录 B 站）</p>
      {:else if subtitles.length}
        {#each subtitles as item (item.key)}
          <button class="lyric-panel__row" type="button" class:selected={selected === item} aria-pressed={selected === item} disabled={busy} onclick={() => void choose(item)}>
            <span class="lyric-panel__title">{item.title}</span>
            <span class="lyric-panel__meta">{item.source === 'bili-cc' ? '人工字幕' : 'AI 字幕'} · {item.lines.length} 行</span>
          </button>
        {/each}
      {/if}
    </section>
  {/if}

  <section class="lyric-panel__section" aria-label="歌词候选">
    <h4>歌词候选</h4>
    {#if searching && !candidates.length}
      <p class="lyric-panel__hint">正在匹配…</p>
    {:else if !candidates.length}
      <p class="lyric-panel__hint">没有匹配到歌词，可以改关键词或导入本地歌词</p>
    {:else}
      {#each candidates as item (`${item.source}:${item.key}`)}
        <button class="lyric-panel__row" type="button" class:selected={selected === item} aria-pressed={selected === item} disabled={busy} onclick={() => void choose(item)}>
          <span class="lyric-panel__title">{item.title}</span>
          <span class="lyric-panel__meta">{item.artist || '未知歌手'} · {formatTime(item.duration)} · {LYRIC_SOURCE_LABELS[item.source]}{item.hasWordSync ? ' · 逐字' : ''} · {item.confidence >= 0.85 ? '高匹配' : '需核对版本'}</span>
        </button>
      {/each}
    {/if}
  </section>

  {#if selected}
    <section class="lyric-panel__preview" aria-label="歌词预览">
      <h4>预览</h4>
      {#if preview.length}
        {#each preview as line, index (index)}
          <p><span>{formatTime(line.time)}</span>{line.text}</p>
        {/each}
      {:else}
        <p class="lyric-panel__hint">{previewStatus === 'loading' ? '正在读取歌词…' : previewStatus === 'error' ? '读取失败，点击候选重试' : '这首没有歌词'}</p>
      {/if}
      <button class="lyric-panel__apply" type="button" disabled={busy || !preview.length} onclick={() => void apply()}>采用这首</button>
    </section>
  {/if}

  <div class="lyric-panel__footer">
    <label class="lyric-panel__import">
      <input type="file" accept=".lrc,.txt,text/plain" onchange={importFile} />
      <span>导入本地歌词</span>
    </label>
    <button type="button" disabled={busy} onclick={() => void reset()}>恢复自动匹配</button>
  </div>

  {#if localMessage}
    <p class="lyric-panel__message" aria-live="polite">{localMessage}</p>
  {/if}
</div>

<style>
  .lyric-panel { display: grid; align-content: start; gap: 8px; min-width: 0; padding: 4px 16px 12px; overflow-y: auto; overscroll-behavior: contain; }
  .lyric-panel__back { display: flex; align-items: center; gap: 6px; padding: 6px 0; color: var(--text-secondary); font-size: 13px; font-weight: 500; text-align: left; }
  .lyric-panel__back:hover { color: var(--text); }
  .lyric-panel__status { display: flex; justify-content: space-between; gap: 10px; color: var(--text-secondary); font-size: 12px; }
  .lyric-panel__offset { font-variant-numeric: tabular-nums; }
  .lyric-panel__offsets { display: flex; gap: 6px; flex-wrap: wrap; }
  .lyric-panel__offsets button { min-height: 28px; padding: 0 8px; border: 1px solid var(--border); border-radius: var(--radius-sm); color: var(--text-secondary); font-size: 12px; font-variant-numeric: tabular-nums; }
  .lyric-panel__offsets button:hover { color: var(--text); background: var(--bg-hover); }
  .lyric-panel__search { display: flex; gap: 6px; }
  .lyric-panel__search input { flex: 1; min-width: 0; min-height: 32px; padding: 0 10px; border: 1px solid var(--border); border-radius: var(--radius-sm); background: var(--bg-surface); color: var(--text); font-size: 13px; }
  .lyric-panel__search input:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .lyric-panel__search button { min-height: 32px; padding: 0 12px; border-radius: var(--radius-sm); background: var(--accent-bg); color: var(--accent); font-size: 13px; font-weight: 700; }
  .lyric-panel__search button:disabled { opacity: 0.55; }
  .lyric-panel__filters { display: flex; gap: 6px; }
  .lyric-panel__filters button { min-height: 26px; padding: 0 10px; border-radius: 999px; background: var(--bg-hover); color: var(--text-secondary); font-size: 12px; }
  .lyric-panel__filters button.active { background: var(--accent-bg); color: var(--accent); font-weight: 700; }
  .lyric-panel__section { display: grid; gap: 4px; }
  .lyric-panel__section h4 { margin: 0; color: var(--text-tertiary); font-size: 12px; font-weight: 500; }
  .lyric-panel__row { display: grid; gap: 4px; width: 100%; padding: 10px 12px; border: 1px solid var(--border); border-radius: var(--radius-md); text-align: left; }
  .lyric-panel__calibration summary { cursor: pointer; color: var(--text-secondary); font-size: 13px; padding: 8px 0; }
  .lyric-panel__row:hover { background: var(--bg-hover); }
  .lyric-panel__row.selected { background: var(--accent-bg); border-color: var(--accent); }
  .lyric-panel__title { overflow: hidden; color: var(--text); font-size: 13px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .lyric-panel__meta { overflow: hidden; color: var(--text-tertiary); font-size: 11.5px; text-overflow: ellipsis; white-space: nowrap; }
  .lyric-panel__hint { margin: 0; padding: 4px 2px; color: var(--text-tertiary); font-size: 12px; }
  .lyric-panel__preview { display: grid; gap: 2px; max-height: 190px; padding: 8px; overflow-y: auto; border: 1px solid var(--border); border-radius: var(--radius-sm); }
  .lyric-panel__preview h4 { margin: 0 0 4px; color: var(--text-tertiary); font-size: 12px; font-weight: 500; }
  .lyric-panel__preview p { display: flex; gap: 8px; margin: 0; color: var(--text-secondary); font-size: 12px; }
  .lyric-panel__preview p span { flex: none; color: var(--text-tertiary); font-variant-numeric: tabular-nums; }
  .lyric-panel__apply { min-height: 32px; margin-top: 6px; border-radius: var(--radius-sm); background: var(--accent); color: #fff; font-size: 13px; font-weight: 700; }
  .lyric-panel__apply:disabled { opacity: 0.55; }
  .lyric-panel__footer { display: flex; gap: 8px; align-items: center; padding-top: 4px; border-top: 1px solid var(--border); }
  .lyric-panel__footer button,
  .lyric-panel__import span { min-height: 30px; display: inline-flex; align-items: center; padding: 0 10px; border: 1px solid var(--border); border-radius: var(--radius-sm); color: var(--text-secondary); font-size: 12px; }
  .lyric-panel__footer button:hover,
  .lyric-panel__import:hover span { color: var(--text); background: var(--bg-hover); }
  .lyric-panel__import input { position: absolute; width: 1px; height: 1px; opacity: 0; pointer-events: none; }
  .lyric-panel__import { display: inline-flex; cursor: pointer; }
  .lyric-panel__import input:focus-visible + span { outline: 2px solid var(--accent); outline-offset: 2px; }
  .lyric-panel__message { margin: 0; color: var(--accent); font-size: 12px; }

  /* 手机端：面板在底部二级面板里，触控目标一律 ≥44px，文字放大一档 */
  :global(html.mobile-runtime) .lyric-panel { gap: 10px; padding: 4px 16px 16px; }
  :global(html.mobile-runtime) .lyric-panel__status { font-size: 13px; }
  /* 五个校准按钮排一行，别折到第二行 */
  :global(html.mobile-runtime) .lyric-panel__offsets { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 6px; }
  :global(html.mobile-runtime) .lyric-panel__offsets button { min-width: 0; min-height: 44px; padding: 0 4px; font-size: 13px; }
  :global(html.mobile-runtime) .lyric-panel__search input { min-height: 44px; font-size: 15px; }
  :global(html.mobile-runtime) .lyric-panel__search button { min-height: 44px; padding: 0 16px; font-size: 14px; }
  :global(html.mobile-runtime) .lyric-panel__filters button { min-height: 44px; padding: 0 16px; font-size: 13.5px; }
  :global(html.mobile-runtime) .lyric-panel__section h4 { font-size: 13px; }
  :global(html.mobile-runtime) .lyric-panel__row { min-height: 52px; justify-content: center; padding: 8px 10px; }
  :global(html.mobile-runtime) .lyric-panel__title { font-size: 15px; }
  :global(html.mobile-runtime) .lyric-panel__meta { font-size: 12.5px; }
  :global(html.mobile-runtime) .lyric-panel__preview { max-height: 40vh; padding: 10px; }
  :global(html.mobile-runtime) .lyric-panel__preview h4 { font-size: 13px; }
  :global(html.mobile-runtime) .lyric-panel__preview p { font-size: 13px; line-height: 1.5; }
  :global(html.mobile-runtime) .lyric-panel__apply { min-height: 46px; font-size: 15px; }
  :global(html.mobile-runtime) .lyric-panel__footer { flex-wrap: wrap; gap: 10px; padding-top: 10px; }
  :global(html.mobile-runtime) .lyric-panel__footer button,
  :global(html.mobile-runtime) .lyric-panel__import span { min-height: 44px; padding: 0 16px; font-size: 13.5px; }
  :global(html.mobile-runtime) .lyric-panel__message { font-size: 13px; }
</style>
