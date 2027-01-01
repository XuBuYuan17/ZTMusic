<script lang="ts">
  import { onMount } from 'svelte'
  import type { Song, SongId } from '../../types/music.ts'
  import { musicService } from '../../music/service.ts'
  import { player } from '../../stores/player.svelte.ts'
  import { toSongRows } from '../song-row.ts'
  import Icon from '../ui/Icon.svelte'
  import { clearSearchHistory, forgetSearch, readSearchHistory } from '../../search/history.ts'

  // 搜索起始页自成一屏：历史、热榜、探索入口都在这里，父页面只管「搜什么」。
  // 历史每次挂载都重读：父页面搜索时只负责写 localStorage，列表由这里刷新。
  let { onQuery, onFocusInput, importNotice = '' }: {
    onQuery: (term: string) => void
    onFocusInput: () => void
    importNotice?: string
  } = $props()

  /** 分类入口都是真实搜索词，点了就搜；不做装饰性按钮 */
  const DISCOVER: Array<{ label: string; hint: string; query: string; tone: string }> = [
    { label: 'ACG', hint: '游戏与动漫', query: 'ACG', tone: '#7a6da8' },
    { label: '纯音乐', hint: '专注与放松', query: '纯音乐', tone: '#4f7d86' },
    { label: 'Live', hint: '现场演出', query: 'Live', tone: '#9a7350' },
    { label: '同人音乐', hint: '创作者作品', query: '同人音乐', tone: '#6f6aa0' },
    { label: '翻唱', hint: '不同的声音', query: '翻唱', tone: '#5b7d5f' },
    { label: '游戏 OST', hint: '游戏原声', query: '游戏原声', tone: '#56688f' },
  ]

  // 网易云音乐热歌榜；搜索起始页给一个不用打字就能听的入口
  const HOT_CHART_ID = '3778678'
  let hotSongs = $state<Song[]>([])
  let hotState = $state<'idle' | 'loading' | 'ready' | 'error'>('idle')
  let history = $state<string[]>(readSearchHistory())
  const hotRows = $derived(toSongRows(hotSongs))

  onMount(() => {
    void loadHotSongs()
  })

  async function loadHotSongs(): Promise<void> {
    if (hotState !== 'idle') return
    hotState = 'loading'
    try {
      const chart = await musicService.getPlaylist(HOT_CHART_ID as SongId)
      hotSongs = (chart?.tracks ?? []).slice(0, 10)
      hotState = hotSongs.length ? 'ready' : 'error'
    } catch {
      hotState = 'error'
    }
  }

  function removeHistory(term: string): void {
    history = forgetSearch(term, history)
  }

  function clearHistory(): void {
    history = clearSearchHistory()
  }

  // 热榜整榜进队列，从点的这首开始
  function playHot(index: number): void {
    if (hotSongs.length) player.playQueue(hotSongs, Math.max(0, index))
  }
</script>

<section class="sr-start" aria-label="搜索起始页">
  {#if history.length}
    <header class="sr-block-head"><h2>最近搜索</h2><button type="button" onclick={clearHistory}>清空</button></header>
    <div class="sr-history">
      {#each history as term (term)}
        <span class="sr-history__chip">
          <button type="button" class="sr-history__term" onclick={() => onQuery(term)}>
            <Icon name="clock" size={14} strokeWidth={1.6} />
            <span>{term}</span>
          </button>
          <button type="button" class="sr-history__remove" aria-label={`删除搜索记录 ${term}`} onclick={() => removeHistory(term)}>
            <Icon name="close" size={12} strokeWidth={2} />
          </button>
        </span>
      {/each}
    </div>
  {/if}

  {#if hotState !== 'error'}
    <header class="sr-block-head">
      <h2>歌曲热榜</h2>
      {#if hotState === 'ready'}<button type="button" onclick={() => playHot(0)}>播放全部</button>{/if}
    </header>
    {#if hotState === 'ready'}
      <ol class="sr-heat">
        {#each hotRows as row, index (row.id ?? index)}
          <li>
            <button type="button" class="sr-heat__item" onclick={() => playHot(index)}>
              <span class="sr-heat__rank" aria-hidden="true">{index + 1}</span>
              <span class="sr-heat__copy">
                <strong>{row.name || '未知歌曲'}</strong>
                <small>{row.artists.map(artist => artist.name).filter(Boolean).join(' / ') || '未知歌手'}</small>
              </span>
            </button>
          </li>
        {/each}
      </ol>
    {:else}
      <p class="sr-heat-loading">正在加载热歌榜…</p>
    {/if}
  {/if}

  <header class="sr-block-head"><h2>探索音乐</h2></header>
  <div class="sr-discover">
    {#each DISCOVER as item (item.label)}
      <button type="button" class="sr-discover__tile" style={`--tile:${item.tone}`} onclick={() => onQuery(item.query)}>
        <strong>{item.label}</strong>
        <small>{item.hint}</small>
      </button>
    {/each}
  </div>

  <button type="button" class="sr-import" onclick={onFocusInput}>
    <span class="sr-import__icon" aria-hidden="true"><Icon name="link" size={18} strokeWidth={1.6} /></span>
    <span class="sr-import__copy"><strong>从链接导入音乐</strong><small>支持网易云音乐链接与 Bilibili 视频链接</small></span>
  </button>
  {#if importNotice}<p class="sr-notice" role="alert">{importNotice}</p>{/if}
</section>

<style>
  .sr-start { display: grid; gap: 12px; }
  .sr-block-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; min-width: 0; }
  .sr-block-head h2 { margin: 0; font-size: 17px; font-weight: 700; line-height: 1.3; }
  .sr-block-head button { min-height: 28px; padding: 0 2px; border: 0; background: transparent; color: var(--text-tertiary); font-size: 12px; cursor: pointer; }
  .sr-block-head button:hover { color: var(--accent); }
  .sr-notice { margin: 0; color: var(--danger); font-size: 13px; }
  .sr-heat-loading { margin: 0; padding: 18px 4px; color: var(--text-tertiary); font-size: 13px; }
  .sr-heat { display: grid; grid-auto-flow: column; grid-template-columns: repeat(2, minmax(0, 1fr)); grid-template-rows: repeat(5, auto); gap: 0 16px; margin: 0; padding: 0; list-style: none; }
  .sr-heat__item { display: flex; align-items: baseline; gap: 8px; width: 100%; min-width: 0; padding: 5px 4px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text); text-align: left; cursor: pointer; transition: background-color var(--dur-fast) var(--ease-out); }
  .sr-heat__item:hover { background: var(--bg-hover); }
  .sr-heat__item:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .sr-heat__rank { flex: none; width: 15px; color: var(--text-tertiary); font-size: 11px; font-variant-numeric: tabular-nums; text-align: right; }
  /* 歌名靠左、歌手靠右对齐，长名字各自省略，不会互相挤掉 */
  .sr-heat__copy { flex: 1; display: flex; align-items: baseline; gap: 8px; min-width: 0; }
  .sr-heat__copy strong { flex: 0 1 auto; min-width: 0; overflow: hidden; font-size: 13px; font-weight: 500; line-height: 1.45; text-overflow: ellipsis; white-space: nowrap; }
  .sr-heat__copy small { flex: 1 1 auto; min-width: 0; overflow: hidden; color: var(--text-tertiary); font-size: 11px; text-align: right; text-overflow: ellipsis; white-space: nowrap; }
  /* 手机上只留前 5 首，单列 */
  :global(html.mobile-runtime) .sr-heat { grid-auto-flow: row; grid-template-columns: minmax(0, 1fr); grid-template-rows: none; gap: 0; }
  :global(html.mobile-runtime) .sr-heat li:nth-child(n + 6) { display: none; }

  .sr-history { display: flex; flex-wrap: wrap; gap: 8px; margin: 0; padding: 0; }
  .sr-history__chip { display: inline-flex; align-items: center; max-width: 100%; border-radius: 999px; background: var(--bg-hover); }
  .sr-history__term { display: inline-flex; align-items: center; gap: 6px; min-width: 0; min-height: 34px; padding: 0 4px 0 12px; border: 0; background: transparent; color: var(--text); font-size: 13px; text-align: left; cursor: pointer; }
  .sr-history__term span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .sr-history__term :global(svg) { flex: none; color: var(--text-tertiary); }
  .sr-history__term:hover { color: var(--accent); }
  .sr-history__remove { display: grid; place-items: center; width: 28px; height: 28px; margin-right: 4px; border: 0; border-radius: 999px; background: transparent; color: var(--text-tertiary); cursor: pointer; }
  .sr-history__remove:hover { background: var(--bg-elevated); color: var(--text); }

  .sr-discover { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
  .sr-discover__tile { display: grid; gap: 3px; align-content: center; min-height: 72px; padding: 12px 14px; border: 1px solid transparent; border-radius: var(--radius-md); background: color-mix(in srgb, var(--tile) 26%, var(--bg-surface)); color: var(--text); text-align: left; cursor: pointer; transition: background-color var(--dur-fast); }
  .sr-discover__tile:hover { background: color-mix(in srgb, var(--tile) 38%, var(--bg-surface)); }
  .sr-discover__tile strong { font-size: 15px; font-weight: 700; }
  .sr-discover__tile small { color: color-mix(in srgb, var(--text) 62%, transparent); font-size: 12px; }

  .sr-import { display: flex; align-items: center; gap: 12px; width: 100%; min-height: 62px; margin-top: 4px; padding: 12px 4px; border: 0; border-top: 1px solid var(--border); background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .sr-import__icon { display: grid; place-items: center; flex: none; width: 34px; height: 34px; border-radius: 50%; background: var(--bg-surface); color: var(--text-secondary); }
  .sr-import__copy { display: grid; flex: 1; min-width: 0; gap: 2px; }
  .sr-import__copy strong { font-size: 14px; font-weight: 500; }
  .sr-import__copy small { color: var(--text-tertiary); font-size: 12px; }
  .sr-import :global(svg:last-child) { flex: none; color: var(--text-tertiary); }
  .sr-import:hover .sr-import__copy strong { color: var(--accent); }

  @media (min-width: 1120px) {
    .sr-discover { grid-template-columns: repeat(3, minmax(0, 1fr)); }
  }
  :global(html.mobile-runtime) .sr-block-head h2 { font-size: 16px; }
  :global(html.mobile-runtime) .sr-block-head button { min-height: 44px; }
  :global(html.mobile-runtime) .sr-heat__item { min-height: 44px; align-items: center; padding-block: 0; }
  :global(html.mobile-runtime) .sr-history__term { min-height: 44px; }
  :global(html.mobile-runtime) .sr-history__remove { width: 44px; height: 44px; }
</style>
