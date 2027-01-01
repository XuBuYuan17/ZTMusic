<script lang="ts">
  import Icon from '../ui/Icon.svelte'

  type CategoryOption = { key: string; label: string; count: number }
  type SourceOption = { key: string; label: string }

  let {
    keyword = $bindable(''),
    loading = false,
    showControls = false,
    sourceOptions = [],
    sourceFilter = 'all',
    categories = [],
    activeCategory = 'all',
    filterLong = false,
    onSearch,
    onClear,
    onInput,
    onCompositionStart,
    onCompositionEnd,
    onSelectSource,
    onSelectCategory,
    onToggleFilterLong,
  }: {
    keyword?: string
    loading?: boolean
    showControls?: boolean
    sourceOptions?: SourceOption[]
    sourceFilter?: string
    categories?: CategoryOption[]
    activeCategory?: string
    filterLong?: boolean
    onSearch: () => void
    onClear: () => void
    onInput: (value: string) => void
    onCompositionStart: () => void
    onCompositionEnd: () => void
    onSelectSource: (key: string) => void
    onSelectCategory: (key: string) => void
    onToggleFilterLong: () => void
  } = $props()

  let inputEl = $state<HTMLInputElement | null>(null)
  const sourceIndex = $derived(Math.max(0, sourceOptions.findIndex(option => option.key === sourceFilter)))

  export function focus(): void {
    inputEl?.focus()
  }
</script>

<div class="sr-head">
  <div class="sr-top">
    <h1 class="sr-title">搜索</h1>
    <form class="sr-bar" onsubmit={(event) => {
      event.preventDefault()
      if (document.documentElement.classList.contains('mobile-runtime')) inputEl?.blur()
      onSearch()
    }}>
      <button class="sr-bar__submit" type="submit" disabled={!keyword.trim() || loading} aria-label="搜索">
        <Icon name="search" size={17} strokeWidth={1.8} />
      </button>
      <input
        class="sr-bar__input"
        type="search"
        aria-label="搜索音乐"
        enterkeyhint="search"
        placeholder="搜索歌曲、歌手或粘贴链接"
        bind:this={inputEl}
        bind:value={keyword}
        oncompositionstart={onCompositionStart}
        oncompositionend={onCompositionEnd}
        oninput={(event) => onInput((event.currentTarget as HTMLInputElement).value)}
      />
      {#if keyword}
        <button type="button" class="sr-bar__clear" onclick={onClear} aria-label="清空搜索">
          <Icon name="close" size={14} strokeWidth={2} />
        </button>
      {/if}
    </form>
    {#if sourceOptions.length}
      <div class="sr-segment" style={`--seg-index: ${sourceIndex}`} role="group" aria-label="音源筛选">
        <span class="sr-segment__thumb" aria-hidden="true"></span>
        {#each sourceOptions as option (option.key)}
          <button type="button" class:active={sourceFilter === option.key} aria-pressed={sourceFilter === option.key} onclick={() => onSelectSource(option.key)}>{option.label}</button>
        {/each}
      </div>
    {/if}
  </div>

  {#if showControls}
    <div class="sr-row-2">
      <div class="sr-tabs" role="group" aria-label="内容分类">
        {#each categories as category (category.key)}
          <button type="button" class:active={activeCategory === category.key} aria-current={activeCategory === category.key} onclick={() => onSelectCategory(category.key)}>
            <span>{category.label}</span><em>{category.count}</em>
          </button>
        {/each}
      </div>
      <div class="sr-row-2__right">
        {#if sourceOptions.length}
          <div class="sr-mobile-sources" role="group" aria-label="音源筛选">
            {#each sourceOptions as option (option.key)}
              <button type="button" class:active={sourceFilter === option.key} aria-pressed={sourceFilter === option.key} onclick={() => onSelectSource(option.key)}>{option.label}</button>
            {/each}
          </div>
        {/if}
        <button
          type="button"
          class="sr-filter"
          class:active={filterLong}
          aria-pressed={filterLong}
          aria-label="过滤长视频 (>15m)"
          title="隐藏时长超过 15 分钟的 B 站长视频与长音频"
          onclick={onToggleFilterLong}
        >
          <span class="sr-filter__dot" aria-hidden="true"></span>
          <span class="sr-filter__label sr-filter__label--full">过滤长视频 (&gt;15m)</span>
          <span class="sr-filter__label sr-filter__label--short">长视频</span>
        </button>
      </div>
    </div>
  {/if}
</div>

<style>
  .sr-head {
    position: sticky;
    top: 0;
    z-index: 30;
    display: grid;
    gap: 0;
    min-width: 0;
    margin: -8px 0 22px;
    padding: 8px 0 0;
    background: var(--bg);
    border-bottom: 0;
    box-shadow: none;
  }
  .sr-top { display: flex; align-items: center; gap: 16px; min-width: 0; margin-bottom: 10px; }
  .sr-title { flex: none; margin: 0; color: var(--text); font-size: 24px; line-height: 32px; font-weight: 700; }
  .sr-bar {
    position: relative;
    flex: 1 1 auto;
    min-width: 0;
    height: 42px;
    display: flex;
    align-items: center;
    margin: 0;
    border: 1px solid var(--border);
    border-radius: 999px;
    background: var(--bg-elevated);
    transition: border-color .18s ease, box-shadow .18s ease, background-color .18s ease;
  }
  .sr-bar:focus-within { border-color: var(--accent); box-shadow: 0 0 0 3px var(--accent-bg); }
  .sr-bar__submit { position: absolute; left: 4px; top: 50%; transform: translateY(-50%); flex: none; display: grid; place-items: center; width: 32px; height: 32px; padding: 0; border: 0; border-radius: 999px; background: transparent; color: var(--text-tertiary); cursor: pointer; pointer-events: none; }
  .sr-bar__input {
    width: 100%;
    height: 100%;
    min-width: 0;
    padding: 0 38px 0 42px;
    border: 0;
    border-radius: inherit;
    background: transparent;
    color: var(--text);
    font: inherit;
    font-size: 14px;
    outline: none;
    -webkit-appearance: none;
    appearance: none;
    text-overflow: ellipsis;
  }
  .sr-bar__input::placeholder { color: var(--text-tertiary); }
  .sr-bar__input:focus, .sr-bar__input:focus-visible { outline: none; }
  :global(html:not(.mobile-runtime) .sr-bar .sr-bar__input:focus-visible),
  :global(html.mobile-runtime) .sr-bar__input:focus-visible { outline: none; }
  .sr-bar__input::-webkit-search-cancel-button, .sr-bar__input::-webkit-search-decoration { display: none; -webkit-appearance: none; }
  .sr-bar__clear {
    position: absolute;
    right: 9px;
    top: 50%;
    transform: translateY(-50%);
    display: grid;
    place-items: center;
    width: 24px;
    height: 24px;
    padding: 0;
    border: 0;
    border-radius: 999px;
    background: var(--bg-hover);
    color: var(--text-secondary);
    cursor: pointer;
    transition: background-color .15s ease, color .15s ease;
  }
  .sr-bar__clear:hover { background: var(--bg-elevated); color: var(--text); }

  .sr-segment {
    position: relative;
    display: inline-grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    flex: none;
    padding: 3px;
    border: 1px solid var(--border);
    border-radius: 999px;
    background: var(--bg-elevated);
  }
  .sr-segment__thumb {
    position: absolute;
    top: 3px;
    bottom: 3px;
    left: 3px;
    width: calc((100% - 6px) / 3);
    border-radius: 999px;
    background: var(--bg-hover);
    transform: translateX(calc(var(--seg-index, 0) * 100%));
    transition: transform 280ms cubic-bezier(.22, 1, .36, 1);
    pointer-events: none;
  }
  .sr-segment button { position: relative; z-index: 1; min-height: 26px; padding: 0 12px; border: 0; border-radius: 999px; background: transparent; color: var(--text-secondary); font-size: 12px; font-weight: 500; white-space: nowrap; cursor: pointer; transition: color .16s ease; }
  .sr-segment button:hover { color: var(--text); }
  .sr-segment button.active { color: var(--text); font-weight: 700; }

  .sr-row-2 { display: flex; align-items: center; justify-content: space-between; gap: 12px; min-width: 0; }
  .sr-tabs { display: flex; align-items: center; gap: 22px; min-width: 0; overflow-x: auto; scrollbar-width: none; flex-shrink: 0; }
  .sr-tabs::-webkit-scrollbar { display: none; }
  .sr-tabs button { position: relative; flex: none; display: inline-flex; align-items: baseline; gap: 5px; padding: 2px 0 11px; border: 0; background: transparent; color: var(--text-secondary); font-size: 13.5px; line-height: 20px; font-weight: 500; white-space: nowrap; cursor: pointer; transition: color .16s ease; }
  .sr-tabs button:hover { color: var(--text); }
  .sr-tabs button.active { color: var(--text); font-weight: 700; }
  .sr-tabs button.active::after { content: ''; position: absolute; left: 0; right: 0; bottom: -1px; height: 2px; border-radius: 999px; background: var(--accent); }
  .sr-tabs em { color: var(--text-tertiary); font-size: 11px; font-style: normal; font-weight: 500; }
  .sr-row-2__right { display: flex; align-items: center; gap: 8px; flex: none; margin-left: auto; padding-bottom: 6px; }
  .sr-mobile-sources { display: none; align-items: center; gap: 5px; }
  .sr-mobile-sources button { min-height: 30px; padding: 0 11px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-elevated); color: var(--text-secondary); font-size: 12px; font-weight: 500; white-space: nowrap; cursor: pointer; }
  .sr-mobile-sources button.active { background: var(--bg-hover); color: var(--text); font-weight: 700; }
  .sr-filter { display: inline-flex; align-items: center; justify-content: center; flex: none; gap: 7px; height: 30px; padding: 0 12px 0 11px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-elevated); color: var(--text-secondary); font-size: 12px; font-weight: 500; line-height: 1; white-space: nowrap; cursor: pointer; transition: background-color .16s ease, border-color .16s ease, color .16s ease; }
  .sr-filter:hover { color: var(--text); border-color: var(--text-tertiary); }
  .sr-filter.active { border-color: var(--accent); background: var(--accent-bg); color: var(--accent); font-weight: 700; }
  .sr-filter__dot { width: 7px; height: 7px; border-radius: 50%; background: currentColor; opacity: .45; }
  .sr-filter__label--short { display: none; }
  .sr-filter.active .sr-filter__dot { opacity: 1; }

  :global(html.mobile-runtime) .sr-head {
    margin: 0 calc(-1 * max(var(--mobile-content-gutter, 16px), env(safe-area-inset-left))) 12px;
    padding: 8px max(var(--mobile-content-gutter, 16px), env(safe-area-inset-left)) 0 max(var(--mobile-content-gutter, 16px), env(safe-area-inset-right));
  }
  :global(html.mobile-runtime) .sr-top { gap: 10px; margin-bottom: 8px; }
  :global(html.mobile-runtime) .sr-title { display: none; }
  :global(html.mobile-runtime) .sr-bar { width: 100%; height: 46px; }
  :global(html.mobile-runtime) .sr-bar__submit { width: 36px; height: 36px; }
  :global(html.mobile-runtime) .sr-bar__clear { right: 7px; width: 30px; height: 30px; }
  :global(html.mobile-runtime) .sr-bar__input { font-size: 16px; }
  :global(html.mobile-runtime) .sr-bar__input::placeholder { font-size: 14px; }
  :global(html.mobile-runtime) .sr-segment { display: none; }
  :global(html.mobile-runtime) .sr-row-2 {
    flex-direction: column;
    align-items: stretch;
    gap: 4px;
    overflow: visible;
  }
  :global(html.mobile-runtime) .sr-tabs {
    width: 100%;
    gap: 4px;
    overflow-x: auto;
    padding: 0;
    border: 0;
    border-radius: 0;
    background: transparent;
  }
  :global(html.mobile-runtime) .sr-tabs button::before { content: ''; position: absolute; inset: -7px 0; }
  :global(html.mobile-runtime) .sr-tabs button {
    flex: 1 1 0;
    min-width: 0;
    min-height: 30px;
    justify-content: center;
    align-items: center;
    padding: 0 6px;
    border-radius: 999px;
    font-size: 12.5px;
    line-height: 1;
  }
  :global(html.mobile-runtime) .sr-tabs button.active { background: var(--bg-elevated); }
  :global(html.mobile-runtime) .sr-tabs button.active::after { display: none; }
  :global(html.mobile-runtime) .sr-row-2__right {
    width: 100%;
    flex-wrap: nowrap;
    gap: 6px;
    margin-left: 0;
    padding-bottom: 0;
  }
  :global(html.mobile-runtime) .sr-mobile-sources {
    display: inline-flex;
    flex: 1 1 0;
    min-width: 0;
    gap: 2px;
    padding: 1px;
    border: 1px solid var(--border);
    border-radius: 999px;
    background: var(--bg-elevated);
  }
  :global(html.mobile-runtime) .sr-mobile-sources button::before { content: ''; position: absolute; inset: -7px 0; }
  :global(html.mobile-runtime) .sr-mobile-sources button {
    position: relative;
    flex: 1 1 0;
    min-width: 0;
    min-height: 30px;
    padding: 0 6px;
    border: 0;
    background: transparent;
    font-size: 12px;
  }
  :global(html.mobile-runtime) .sr-mobile-sources button.active {
    background: var(--bg-hover);
    box-shadow: inset 0 0 0 1px var(--border);
  }
  :global(html.mobile-runtime) .sr-filter::before { content: ''; position: absolute; inset: -5px -4px; }
  :global(html.mobile-runtime) .sr-filter {
    position: relative;
    flex: none;
    min-height: 34px;
    padding: 0 10px;
    font-size: 11.5px;
    touch-action: manipulation;
  }
  :global(html.mobile-runtime) .sr-filter__label--full { display: none; }
  :global(html.mobile-runtime) .sr-filter__label--short { display: inline; }
  @media (prefers-reduced-motion: reduce) {
    .sr-bar, .sr-segment__thumb, .sr-filter, .sr-bar__clear { transition: none; }
  }
</style>
