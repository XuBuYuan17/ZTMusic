<script lang="ts">
  import { listeningTime } from '../../services/listening-report.ts'
  import type { WallCell } from './chart-cells.ts'

  // 纯展示：热力图 / 整月日历 / 单行条形图。数据与分级都由页面算好传进来。
  let { period, yearBlocks, weekCells, monthGrid, hourCells, weekdayCells, todayKey }: {
    period: 'all' | 'week' | 'month'
    yearBlocks: { year: string; cells: WallCell[]; slots: (WallCell | null)[]; cols: number; marks: { key: string; label: string; start: number; span: number }[]; active: number; caption: string }[]
    weekCells: WallCell[]
    monthGrid: { slots: (WallCell | null)[]; caption: string }
    hourCells: WallCell[]
    weekdayCells: WallCell[]
    todayKey: string
  } = $props()

  const weekdayNames = ['一', '二', '三', '四', '五', '六', '日']

  // ponytail: 365 个格子逐个做 tab 停靠点会毁掉键盘导航，所以整块图当成一张 role="img" 用汇总标签念，
  // 逐格详情只在 title 里。要逐格键盘可达就得改成 roving tabindex。
  function revealLatestDays(node: HTMLElement) {
    const observer = new ResizeObserver(() => {
      if (document.documentElement.classList.contains('mobile-runtime')) node.scrollLeft = node.scrollWidth
    })
    observer.observe(node)
    const grid = node.querySelector('.wall-grid-heat')
    if (grid) observer.observe(grid)
    return { destroy: () => observer.disconnect() }
  }
</script>

{#snippet heat(slots: (WallCell | null)[], cols: number, marks: { key: string; label: string; start: number; span: number }[], label: string)}
  <div class="wall-figure wall-figure-heat" class:wall-figure-compact={cols <= 12} style={`--wall-cell-size:${cols > 22 ? 10 : cols <= 12 ? 26 : 12}px`} role="img" aria-label={label}>
    <div class="wall-weekdays">{#each ['一', '', '三', '', '五', '', '日'] as text}<span>{text}</span>{/each}</div>
    <div class="wall-scroll" use:revealLatestDays>
      <div class="wall-months" style={`grid-template-columns:repeat(${cols},var(--wall-cell-size))`}>
        {#each marks as mark, i (mark.key)}{#if i > 0 || mark.span > 1 || marks.length === 1}<span style={`grid-column:${mark.start + 1}/span ${mark.span}`}>{mark.label}</span>{/if}{/each}
      </div>
      <div class="wall-grid wall-grid-heat">
        {#each slots as cell, i (cell?.key ?? `blank${i}`)}
          <span class="wall-cell" class:wall-cell-blank={!cell} style={`--fill:${(cell?.level ?? 0) * 18}%`} title={cell ? `${cell.caption}：${listeningTime(cell.value)}` : undefined}></span>
        {/each}
      </div>
    </div>
  </div>
  <div class="wall-legend" aria-hidden="true"><span class="wall-scroll-hint">左右滑动查看更多</span><span>少</span>{#each [0, 18, 36, 54, 72, 90] as fill}<i class="wall-cell" style={`--fill:${fill}%`}></i>{/each}<span>多</span></div>
{/snippet}

{#snippet week(cells: WallCell[])}
  <div class="wall-figure wall-week-figure" role="img" aria-label={`本周聆听分布，${cells[0]?.key || '—'} 至 ${cells.at(-1)?.key || '—'}`}>
    <div class="wall-week-strip">
      {#each weekdayNames as weekday, i}
        {@const cell = cells.find(day => (new Date(`${day.key}T12:00:00`).getDay() + 6) % 7 === i)}
        <div class="wall-week-day">
          <span class="wall-cell" class:wall-cell-future={!cell || cell.key > todayKey} style={`--fill:${(cell && cell.key <= todayKey ? cell.level : 0) * 18}%`} title={cell ? `${cell.caption}：${listeningTime(cell.value)}` : undefined}>{cell?.label ?? ''}</span>
          <span class="wall-week-label">{weekday}</span>
        </div>
      {/each}
    </div>
  </div>
{/snippet}

{#snippet calendar()}
  <div class="cal" role="img" aria-label={monthGrid.caption}>
    <div class="cal-head">{#each weekdayNames as weekday}<span>{weekday}</span>{/each}</div>
    <div class="cal-body">
      {#each monthGrid.slots as cell, i (cell?.key ?? `blank${i}`)}
        <span class="cal-cell" class:cal-blank={!cell} class:cal-future={!!cell && cell.key > todayKey} class:cal-today={cell?.key === todayKey}
          style={`--fill:${(cell?.level ?? 0) * 18}%`} title={cell ? `${cell.caption}：${listeningTime(cell.value)}` : undefined}>
          {cell ? Number(cell.key.slice(8)) : ''}
        </span>
      {/each}
    </div>
  </div>
{/snippet}

<!-- 单行版：一格一小时 / 一格一天，刻度用 step 抽稀，否则 24 个数字糊成一片 -->
{#snippet strip(cells: WallCell[], step: number, label: string)}
  <div class="wall-figure wall-figure-strip" role="img" aria-label={label}>
    <div class="wall-grid wall-grid-strip">
      {#each cells as cell (cell.key)}
        <span class="wall-cell" style={`--fill:${cell.level * 18}%`} title={`${cell.caption}：${listeningTime(cell.value)}`}></span>
      {/each}
    </div>
    <div class="wall-axis" style={`grid-template-columns:repeat(${cells.length},minmax(0,1fr))`}>
      {#each cells as cell, i (cell.key)}<span>{i % step ? '' : cell.label}</span>{/each}
    </div>
  </div>
{/snippet}

<section class="report-rhythm">
  <div class="section-heading">
    <div><h2>聆听的日常</h2></div>
    <span>{period === 'all' ? `${yearBlocks[0]?.cells[0]?.key || '—'} 至 ${yearBlocks.at(-1)?.cells.at(-1)?.key || '—'}` : period === 'week' ? '本周' : '本月'} · 一格一天</span>
  </div>
  {#if period === 'week'}
    {@render week(weekCells)}
    <p class="figure-caption">图 1 · 本周一到周日，虚线是还没到的日子</p>
  {:else if period === 'month'}
    {@render calendar()}
    <p class="figure-caption">图 1 · 本月的每一天，颜色越深听得越久</p>
  {:else}
    {#each yearBlocks as block (block.year)}
      <div class="wall-year">
        <p class="wall-year-label">{block.year} 年<span>{block.active} 天有记录</span></p>
        {@render heat(block.slots, block.cols, block.marks, block.caption)}
      </div>
    {/each}
    {#if !yearBlocks.length}<p class="ranking-empty">还没有可以画的足迹。</p>{/if}
    <p class="figure-caption">图 1 · 从第一段记录开始，一年一张；颜色越深听得越久</p>
  {/if}
</section>

<div class="report-clocks">
  <section class="report-rhythm"><div class="section-heading"><div><h2>聆听的时钟</h2></div><span>{period === 'all' ? '累计' : period === 'week' ? '本周' : '本月'} · 一格一小时</span></div>
    {@render strip(hourCells, 3, '每小时聆听时长')}
    <p class="figure-caption">图 2 · 一天 24 小时的分布</p>
  </section>
  <section class="report-rhythm"><div class="section-heading"><div><h2>一周的分布</h2></div><span>{period === 'all' ? '累计' : period === 'week' ? '本周' : '本月'} · 一格一天</span></div>
    {@render strip(weekdayCells, 1, '每星期聆听时长')}
    <p class="figure-caption">图 3 · 周一到周日</p>
  </section>
</div>

<style>
  .report-rhythm { padding: 26px 0; border-bottom: 1px solid var(--border); }
  .section-heading { display: flex; align-items: baseline; justify-content: space-between; gap: 12px; margin-bottom: 18px; }
  .section-heading h2 { margin: 0; font-size: 17px; font-weight: 400; }
  .section-heading > span { flex-shrink: 0; color: var(--text-tertiary); font-size: 11px; }
  .figure-caption { margin: 10px 0 0; color: var(--text-tertiary); font-size: 11px; line-height: 1.7; }

  /* 热力图：颜色深浅代替柱高。空格子要比页面底色深一档，否则整块糊成散点 */
  .wall-figure { --wall-empty: var(--bg-layer); --wall-cell-size: 12px; display: grid; max-width: 100%; gap: 4px 8px; }
  .wall-figure-heat { grid-template-columns: 20px minmax(0, 1fr); align-items: start; }
  .wall-figure-compact { grid-template-columns: 20px max-content; justify-content: center; }
  .wall-scroll { min-width: 0; max-width: 100%; display: grid; grid-template-columns: max-content; gap: 4px; overflow-x: auto; overscroll-behavior-x: contain; scrollbar-width: thin; padding-bottom: 6px; }
  .wall-months { display: grid; width: max-content; height: 18px; gap: 2px; color: var(--text-tertiary); font-size: 10px; line-height: 18px; }
  .wall-months span { overflow: visible; white-space: nowrap; }
  .wall-weekdays { display: grid; grid-template-rows: repeat(7, var(--wall-cell-size)); align-items: center; gap: 3px; margin-top: 22px; color: var(--text-tertiary); font-size: 10px; line-height: 1; text-align: right; }
  .wall-grid { display: grid; grid-auto-flow: column; gap: 3px; }
  .wall-grid-heat { width: max-content; grid-template-rows: repeat(7, var(--wall-cell-size)); grid-auto-columns: var(--wall-cell-size); gap: 2px; }
  .wall-grid-strip { grid-template-rows: 26px; grid-auto-columns: minmax(0, 1fr); }
  .wall-figure-strip { grid-template-columns: minmax(0, 1fr); }
  .wall-figure-strip .wall-grid { grid-area: 1 / 1; }
  .wall-axis { grid-area: 2 / 1; display: grid; gap: 3px; color: var(--text-tertiary); font-size: 10px; line-height: 1; }
  .wall-cell { border-radius: 2px; background: color-mix(in srgb, var(--accent) var(--fill), var(--wall-empty)); }
  .wall-cell-blank { visibility: hidden; }
  .wall-year { display: grid; gap: 6px; margin-bottom: 18px; }
  .wall-year:last-of-type { margin-bottom: 0; }
  .wall-year-label { display: flex; align-items: baseline; gap: 10px; margin: 0; color: var(--text); font-size: 13px; }
  .wall-year-label span { color: var(--text-tertiary); font-size: 11px; }
  .wall-week-figure { display: block; }
  .wall-week-strip { width: min(100%, 460px); display: grid; grid-template-columns: repeat(7, minmax(0, 1fr)); gap: 6px; margin: 0; }
  .wall-week-day { min-width: 0; display: grid; gap: 6px; text-align: center; }
  .wall-week-day .wall-cell { aspect-ratio: 1; display: grid; place-items: center; font-size: 12px; --wall-empty: var(--bg-layer); }
  .wall-week-day .wall-cell-future { border: 1px dashed color-mix(in srgb, var(--text) 22%, transparent); background: color-mix(in srgb, var(--text) 3%, transparent); }
  .wall-week-label { color: var(--text-tertiary); font-size: 11px; line-height: 1; }
  .wall-legend { --wall-empty: var(--bg-layer); display: flex; align-items: center; justify-content: flex-end; gap: 4px; margin-top: 6px; color: var(--text-tertiary); font-size: 10px; }
  .wall-legend i { width: 10px; height: 10px; flex: none; }
  .wall-scroll-hint { display: none; margin-right: auto; }
  .wall-figure-compact + .wall-legend .wall-scroll-hint { display: none; }

  /* 整月日历 */
  .cal { --cal-empty: var(--bg-layer); display: grid; gap: 6px; width: min(100%, 520px); }
  .cal-head { display: grid; grid-template-columns: repeat(7, minmax(0, 1fr)); gap: 6px; color: var(--text-tertiary); font-size: 10px; text-align: center; }
  .cal-body { display: grid; grid-template-columns: repeat(7, minmax(0, 1fr)); gap: 6px; }
  .cal-cell { display: grid; place-items: center; aspect-ratio: 1.15; border-radius: 4px; background: color-mix(in srgb, var(--accent) var(--fill, 0%), var(--cal-empty)); color: color-mix(in srgb, var(--text) 78%, transparent); font-size: 11px; }
  .cal-blank { background: transparent; }
  .cal-future { border: 1px dashed color-mix(in srgb, var(--text) 16%, transparent); background: transparent; color: var(--text-tertiary); }
  .cal-today { outline: 1px solid var(--accent); outline-offset: -1px; color: var(--text); }
  @supports (color: color-mix(in srgb, red, blue)) {
    .wall-figure, .wall-week-day .wall-cell, .wall-legend { --wall-empty: color-mix(in srgb, var(--text) 8%, var(--bg-layer)); }
    .cal { --cal-empty: color-mix(in srgb, var(--text) 6%, var(--bg-layer)); }
  }

  .report-clocks { display: grid; grid-template-columns: minmax(0, 1.4fr) minmax(0, 1fr); gap: 0 40px; }
  .report-clocks > .report-rhythm:last-child { border-bottom: 1px solid var(--border); }

  @media (max-width: 900px) {
    .report-clocks { grid-template-columns: minmax(0, 1fr); gap: 0; }
    .report-clocks > .report-rhythm:first-child { border-bottom: 0; }
  }
  @media (max-width: 680px) {
    .report-rhythm { padding: 20px 0; }
    .section-heading { margin-bottom: 14px; }
    .wall-figure { --wall-empty: var(--md-container-highest); }
    .wall-scroll-hint { display: inline; }
    .wall-grid-strip { grid-template-rows: 22px; }
    .cal { width: 100%; }
    .cal-cell { aspect-ratio: 1; font-size: 10px; }
  }
</style>
