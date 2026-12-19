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
  }: {
    lyricState: ReturnType<typeof useLyrics>
    active?: boolean
    onToast?: (message: string) => void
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
  let appliedKey = $state('')
  let applyingKey = $state('')
  let busy = $state(false)
  let localMessage = $state('')
  let messageTimer: ReturnType<typeof setTimeout> | undefined
  let generation = 0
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
    const target = track
    searching = true
    candidates = []
    appliedKey = ''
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

  async function applyCandidate(candidate: LyricCandidate): Promise<void> {
    if (busy) return
    const candidateKey = `${candidate.source}:${candidate.key}`
    busy = true
    applyingKey = candidateKey
    try {
      await lyricState.adopt(candidate)
      appliedKey = candidateKey
      toast(`已应用：${LYRIC_SOURCE_LABELS[candidate.source]}`)
    } catch (error) {
      toast(error instanceof Error ? error.message : '应用歌词失败')
    } finally {
      applyingKey = ''
      busy = false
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

  function clearSearch(): void {
    generation++
    searching = false
    candidates = []
    appliedKey = ''
    keyword = ''
  }

  onDestroy(() => { generation++; subtitleGeneration++; clearTimeout(messageTimer) })

  $effect(() => {
    const key = trackKey
    const enabled = active
    untrack(() => {
      if (enabled && key && initializedKey === key) return
      generation++; subtitleGeneration++
      candidates = []; subtitles = []; appliedKey = ''; applyingKey = ''
      searching = false; busy = false; subtitleState = 'idle'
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
  {@const itemKey = `${item.source}:${item.key}`}
  <button class="lyric-panel__row" type="button" class:selected={appliedKey === itemKey} aria-pressed={appliedKey === itemKey} disabled={busy} onclick={() => void applyCandidate(item)}>
    <span class="lyric-panel__item"><span class="lyric-panel__title">{item.title}</span>
      <span class="lyric-panel__meta">{subtitle ? (item.source === 'bili-cc' ? '人工字幕' : 'AI 字幕') : (item.artist || '未知歌手') + ' · ' + formatTime(item.duration) + ' · ' + LYRIC_SOURCE_LABELS[item.source] + (item.hasWordSync ? ' · 逐字' : '') + (item.confidence >= 0.85 ? ' · 高匹配' : ' · 核对版本')}</span>
    </span>
    {#if applyingKey === itemKey}<span class="lyric-panel__busy">应用中…</span>{:else if appliedKey === itemKey}<Icon name="check" size={18}/>{/if}
  </button>
{/snippet}

<div class="lyric-panel">
  <div class="lyric-panel__toolbar">
    <div class="lyric-panel__filters" role="group" aria-label="歌词来源">
      {#each FILTERS as item (item.value)}
        <button type="button" class:active={filter === item.value} aria-pressed={filter === item.value} disabled={busy} onclick={() => { filter = item.value; void runSearch() }}>{item.label}</button>
      {/each}
    </div>
    <span class="lyric-panel__current">当前：{lyricState.sourceLabel || '无歌词'}{lyricState.manual ? ' · 手动' : ''}</span>
  </div>
  <div class="lyric-panel__search">
    <Icon name="search" size={16} strokeWidth={1.8} />
    <input bind:value={keyword} type="search" placeholder="歌名 / 歌手" aria-label="搜索歌词" disabled={busy}
      oninput={() => { generation++; searching = false; candidates = []; appliedKey = '' }}
      onkeydown={(event) => { if (event.key === 'Enter' && !event.isComposing) { event.preventDefault(); void runSearch() } }} />
    {#if keyword}
      <button class="lyric-panel__search-clear" type="button" aria-label="清空搜索" disabled={busy} onclick={clearSearch}>
        <Icon name="close" size={13} strokeWidth={2} />
      </button>
    {/if}
    <button class="lyric-panel__search-submit" type="button" aria-label={searching ? '搜索中' : '搜索歌词'} disabled={busy || !keyword.trim()} onclick={() => void runSearch()}>
      {#if searching}<span class="lyric-panel__spinner" aria-hidden="true">…</span>{:else}<Icon name="arrow-left" size={15} strokeWidth={2} />{/if}
    </button>
  </div>

  <div class="source-scroll">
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
  {#if localMessage}<p class="lyric-panel__message" aria-live="polite">{localMessage}</p>{/if}
</div>

<style>
  .lyric-panel { display: flex; flex-direction: column; flex: 1 1 auto; gap: 0; min-width: 0; min-height: 0; overflow: hidden; }
  .lyric-panel__toolbar { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex: none; padding: 0 16px 8px; }
  .lyric-panel__filters { display: flex; gap: 6px; min-width: 0; }
  .lyric-panel__filters button { min-height: 28px; padding: 0 11px; border: 0; border-radius: 999px; background: rgba(255, 255, 255, .08); color: rgba(255, 255, 255, .62); font: inherit; font-size: 12px; cursor: pointer; transition: background-color .16s ease, color .16s ease; }
  .lyric-panel__filters button:hover:not(:disabled) { color: #fff; }
  .lyric-panel__filters button.active { background: var(--accent, #ff3b30); color: #fff; font-weight: 500; }
  .lyric-panel__current { min-width: 0; margin-left: auto; overflow: hidden; color: rgba(255, 255, 255, .44); font-size: 12px; line-height: 1.35; text-align: right; text-overflow: ellipsis; white-space: nowrap; }
  .lyric-panel__search { display: flex; align-items: center; gap: 8px; flex: none; min-height: 40px; margin: 0 16px 8px; padding: 0 6px 0 12px; border-radius: var(--radius-md); background: rgba(255, 255, 255, .08); color: rgba(255, 255, 255, .48); }
  .lyric-panel__search:focus-within { box-shadow: inset 0 0 0 1px rgba(255, 255, 255, .22); }
  .lyric-panel__search > :global(svg) { flex: none; color: rgba(255, 255, 255, .48); }
  .lyric-panel__search input { flex: 1; min-width: 0; height: 38px; padding: 0; border: 0; outline: 0; background: transparent; color: #fff; font: inherit; font-size: 13.5px; -webkit-appearance: none; appearance: none; }
  .lyric-panel__search input::placeholder { color: rgba(255, 255, 255, .38); }
  .lyric-panel__search input::-webkit-search-cancel-button,
  .lyric-panel__search input::-webkit-search-decoration { display: none; -webkit-appearance: none; }
  .lyric-panel__search-clear { flex: none; display: grid; place-items: center; width: 24px; height: 24px; padding: 0; border: 0; border-radius: 50%; background: rgba(255, 255, 255, .1); color: rgba(255, 255, 255, .68); cursor: pointer; transition: background-color .16s ease, color .16s ease; }
  .lyric-panel__search-clear:hover:not(:disabled) { background: rgba(255, 255, 255, .18); color: #fff; }
  .lyric-panel__search-submit { flex: none; display: grid; place-items: center; width: 28px; height: 28px; padding: 0; border: 0; border-radius: var(--radius-sm); background: rgba(255, 255, 255, .12); color: rgba(255, 255, 255, .86); cursor: pointer; transition: background-color .16s ease, color .16s ease; }
  .lyric-panel__search-submit :global(svg) { transform: rotate(180deg); }
  .lyric-panel__search-submit:hover:not(:disabled) { background: rgba(255, 255, 255, .2); color: #fff; }
  .lyric-panel__spinner { font-size: 13px; line-height: 1; }
  .source-scroll { flex: 1 1 auto; min-height: 0; overflow-y: auto; overscroll-behavior: contain; padding: 4px 16px 16px; }
  .lyric-panel__section { display: grid; gap: 2px; }
  .lyric-panel__section h4 { margin: 8px 4px 4px; color: rgba(255, 255, 255, .46); font-size: 12px; font-weight: 500; letter-spacing: .02em; }
  .subtitles { margin-top: 10px; }
  .lyric-panel__row { display: flex; align-items: center; justify-content: space-between; gap: 10px; width: 100%; min-height: 50px; padding: 9px 10px; border: 0; border-radius: var(--radius-md); background: transparent; text-align: left; cursor: pointer; transition: background-color .16s ease, opacity .16s ease; }
  .lyric-panel__item { display: grid; gap: 3px; min-width: 0; }
  .lyric-panel__row :global(svg) { flex: none; color: var(--accent, #ff3b30); }
  .lyric-panel__row:hover:not(:disabled), .lyric-panel__row.selected { background: rgba(255, 255, 255, .08); }
  .lyric-panel__title { color: rgba(255, 255, 255, .92); font-size: 14px; line-height: 1.35; font-weight: 500; overflow-wrap: anywhere; }
  .lyric-panel__meta { color: rgba(255, 255, 255, .42); font-size: 12px; line-height: 1.35; overflow-wrap: anywhere; }
  .lyric-panel__busy { flex: none; color: rgba(255, 255, 255, .64); font-size: 11px; white-space: nowrap; }
  .lyric-panel__hint { margin: 0; padding: 8px 4px; color: rgba(255, 255, 255, .42); font-size: 12px; }
  .lyric-panel__calibration { margin-top: 12px; border-top: 1px solid rgba(255, 255, 255, .1); padding: 4px 0 6px; }
  .lyric-panel__calibration summary { cursor: pointer; color: rgba(255, 255, 255, .64); font-size: 13px; font-weight: 500; padding: 9px 4px; }
  .lyric-panel__offsets { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 4px; }
  .lyric-panel__offsets button { min-height: 32px; border: 0; border-radius: var(--radius-sm); background: rgba(255, 255, 255, .08); color: rgba(255, 255, 255, .68); font: inherit; font-size: 12px; font-variant-numeric: tabular-nums; cursor: pointer; }
  .lyric-panel__offsets button:hover:not(:disabled) { color: #fff; background: rgba(255, 255, 255, .14); }
  .lyric-panel__footer { display: flex; flex-wrap: wrap; gap: 6px; padding-top: 8px; }
  .lyric-panel__footer button,
  .lyric-panel__import span { min-height: 32px; display: inline-flex; align-items: center; padding: 0 10px; border-radius: var(--radius-sm); color: rgba(255, 255, 255, .68); font: inherit; font-size: 12px; cursor: pointer; }
  .lyric-panel__footer button { border: 0; background: rgba(255, 255, 255, .08); }
  .lyric-panel__footer button:hover,
  .lyric-panel__import:hover span { background: rgba(255, 255, 255, .14); color: #fff; }
  .lyric-panel__import { display: inline-flex; cursor: pointer; }
  .lyric-panel__import input { position: absolute; width: 1px; height: 1px; opacity: 0; pointer-events: none; }
  .lyric-panel__import input:focus-visible + span { outline: 2px solid rgba(255, 255, 255, .62); outline-offset: 2px; }
  button:disabled { opacity: .45; cursor: default; }
  button:focus-visible { outline: 2px solid rgba(255, 255, 255, .62); outline-offset: -2px; }
  .lyric-panel__search input:focus-visible { outline: none; }
  .lyric-panel__message { flex: none; margin: 0 16px 10px; padding: 8px 10px; border-radius: var(--radius-sm); background: rgba(255, 255, 255, .1); color: rgba(255, 255, 255, .88); font-size: 12px; }
  :global(html.mobile-runtime) .lyric-panel__toolbar { padding: 0 14px 8px; }
  :global(html.mobile-runtime) .lyric-panel__filters button { min-height: 36px; }
  :global(html.mobile-runtime) .lyric-panel__search { margin: 0 14px 8px; min-height: 44px; }
  :global(html.mobile-runtime) .lyric-panel__search input { font-size: 16px; height: 42px; }
  :global(html.mobile-runtime) .lyric-panel__search-clear { width: 28px; height: 28px; }
  :global(html.mobile-runtime) .lyric-panel__search-submit { width: 34px; height: 34px; }
  :global(html.mobile-runtime) .lyric-panel__offsets button,
  :global(html.mobile-runtime) .lyric-panel__footer button,
  :global(html.mobile-runtime) .lyric-panel__import span { min-height: 40px; }
  :global(html.mobile-runtime) .lyric-panel__row { min-height: 54px; }
  :global(html.mobile-runtime) .source-scroll { padding: 4px 14px 16px; }
  @media (prefers-reduced-motion: reduce) { .lyric-panel__filters button, .lyric-panel__search-clear, .lyric-panel__search-submit, .lyric-panel__row { transition: none; } }
</style>
