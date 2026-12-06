<script lang="ts">
  import { onMount } from 'svelte'
  import { loadListeningReport } from '../../services/listening-report-store.ts'
  import { summarizeReport, listeningTime, LISTENING_RETENTION_DAYS, type ReportPeriod, type ListeningRecord, type ListeningArchive } from '../../services/listening-report.ts'
  import { LISTENING_CHANGE, listeningSaveError, flushListening } from '../../services/listening-recorder.ts'
  import ListeningCharts from '../../components/report/ListeningCharts.svelte'
  import { cellsFromChart, levelOf, monthMarksOf, slotsOf, type WallCell } from '../../components/report/chart-cells.ts'

  let period = $state<ReportPeriod>('all')
  let records = $state<ListeningRecord[]>([])
  let archive = $state<ListeningArchive>()
  let loading = $state(true)
  let error = $state('')
  let saveError = $state('')
  let now = $state(Date.now())
  let request = 0
  const report = $derived(summarizeReport(records, period, now))
  const periods: { id: ReportPeriod; label: string }[] = [{ id: 'all', label: '累计' }, { id: 'week', label: '本周' }, { id: 'month', label: '本月' }]
  const periodLabel = $derived(periods.find(item => item.id === period)?.label || '累计')
  const weekdayNames = ['一', '二', '三', '四', '五', '六', '日']
  const todayKey = $derived.by(() => {
    const date = new Date(now)
    return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`
  })

  // 分级用整段区间的最大值五等分，各年之间的深浅才能横向比较
  const dayMax = $derived(Math.max(1, ...report.chart.map(day => day.milliseconds)))
  const dayCells = $derived(cellsFromChart(report.chart, dayMax))

  // 累计：一年一块热力图，绝不把多年塞进同一张图
  const yearBlocks = $derived.by(() => {
    const groups = new Map<string, WallCell[]>()
    for (const cell of dayCells) {
      const year = cell.key.slice(0, 4)
      const list = groups.get(year)
      if (list) list.push(cell)
      else groups.set(year, [cell])
    }
    return [...groups.entries()].map(([year, cells]) => {
      const { slots, cols } = slotsOf(cells)
      const active = cells.filter(cell => cell.value > 0).length
      return {
        year,
        cells,
        slots,
        cols,
        marks: monthMarksOf(slots, cols),
        active,
        caption: `${year} 年 ${cells[0]!.key} 至 ${cells.at(-1)!.key}，${active} 天有聆听记录`,
      }
    })
  })

  // 本月：整月日历；本周：周一到周日
  const monthGrid = $derived.by(() => ({
    slots: slotsOf(dayCells).slots,
    caption: `${periodLabel}每日聆听，${dayCells[0]?.key || '—'} 至 ${dayCells.at(-1)?.key || '—'}`,
  }))

  const hourCells = $derived<WallCell[]>(report.hours.map((value, hour) => ({ key: `${hour}`, label: `${hour}`, caption: `${String(hour).padStart(2, '0')}:00`, value, level: levelOf(value, Math.max(1, ...report.hours)) })))
  const weekdayCells = $derived<WallCell[]>(report.weekdays.map((value, index) => ({ key: weekdayNames[index]!, label: weekdayNames[index]!, caption: `周${weekdayNames[index]}`, value, level: levelOf(value, Math.max(1, ...report.weekdays)) })))

  async function load() {
    const id = ++request
    saveError = listeningSaveError()
    try {
      const data = await loadListeningReport()
      if (id !== request) return
      records = data.records
      archive = data.archive
      now = Date.now()
      error = ''
    } catch { if (id === request) error = '暂时无法读取听歌记录，已有记录不会被清空。' }
    finally { if (id === request) loading = false }
  }
  onMount(() => {
    void load()
    const refresh = () => { void load() }
    window.addEventListener(LISTENING_CHANGE, refresh)
    const timer = setInterval(() => { now = Date.now() }, 60_000)
    return () => { request++; clearInterval(timer); window.removeEventListener(LISTENING_CHANGE, refresh) }
  })
</script>

<div class="listening-report">
  <header class="report-header">
    <div>
      <p class="kicker">LOCAL LISTENING REPORT</p>
      <h1>听歌报告</h1>
      <p class="subtitle">本机播放记录{#if archive} · 自 {new Date(archive.startedAt).toLocaleDateString('zh-CN')} 起{/if}</p>
    </div>
    <nav aria-label="统计周期">{#each periods as item}<button class:active={period === item.id} aria-pressed={period === item.id} onclick={() => { period = item.id; now = Date.now() }}>{item.label}</button>{/each}</nav>
  </header>

  {#if saveError}<div class="report-notice" role="status">{saveError}<button onclick={() => flushListening()}>重试保存</button></div>{/if}
  {#if error}<div class="report-notice" role="alert">{error}<button onclick={load}>重新加载</button></div>{/if}
  {#if loading}<div class="report-empty" role="status">正在整理你的聆听足迹…</div>
  {:else if !records.length && !(archive?.legacy.playCount)}
    <section class="report-blank">
      <h2>还没有记录</h2>
      <p>播放任意一首歌之后，这里会按本机记录生成一份听歌报告。听满 30 秒计一次有效播放。</p>
    </section>
  {:else if !error || archive}
    <section class="report-hero" aria-label="聆听概览">
      <div class="hero-copy">
        <span class="eyebrow">{periodLabel}聆听时长</span>
        <h2>{listeningTime(report.milliseconds)}</h2>
        <p class="lede">{report.trackCount ? `在 ${report.activeDays} 个日子里，与 ${report.trackCount} 首歌相遇。` : '从下一首歌开始，记录每一段真实的聆听。'}</p>
        <dl class="report-numbers">
          <div><dt>有效播放</dt><dd>{report.plays}<small>次</small></dd></div>
          <div><dt>听过歌曲</dt><dd>{report.trackCount}<small>首</small></dd></div>
          <div><dt>活跃天数</dt><dd>{report.activeDays}<small>天</small></dd></div>
        </dl>
      </div>
    </section>

    <ListeningCharts {period} {yearBlocks} weekCells={dayCells} {monthGrid} {hourCells} {weekdayCells} {todayKey} />

    <div class="report-rankings report-facts">
      <section><div class="section-heading"><div><h2>习惯</h2></div><span>{periodLabel}</span></div>
        {#if report.activeDays}<dl class="fact-list">
          <div><dt>当前连续<small>最长 {report.streak.longest} 天</small></dt><dd>{report.streak.current} 天</dd></div>
          <div><dt>日均聆听<small>按有聆听的日子算</small></dt><dd>{listeningTime(report.averagePerDay)}</dd></div>
          <div><dt>最投入的一天<small>{report.bestDay?.day || '—'}</small></dt><dd>{report.bestDay ? listeningTime(report.bestDay.milliseconds) : '—'}</dd></div>
          <div><dt>单曲循环最多<small>{report.topTrack ? `${report.topTrack.plays} 次有效播放` : '—'}</small></dt><dd title={report.topTrack?.track.name || ''}>{report.topTrack?.track.name || '—'}</dd></div>
        </dl>{:else}<p class="ranking-empty">听上几天，这里会出现你的习惯。</p>{/if}
      </section>
      <section><div class="section-heading"><div><h2>发现</h2></div><span>{periodLabel}</span></div>
        {#if report.activeDays}<dl class="fact-list">
          <div><dt>新遇见的歌<small>第一次听</small></dt><dd>{report.discovered.tracks} 首</dd></div>
          <div><dt>新遇见的歌手<small>第一次听</small></dt><dd>{report.discovered.artists} 位</dd></div>
          <div><dt>听过的歌手<small>不重复</small></dt><dd>{report.diversity.artists} 位</dd></div>
          <div><dt>重复度<small>平均每首歌</small></dt><dd>{report.trackCount ? (report.plays / report.trackCount).toFixed(1) : '0'} 次</dd></div>
        </dl>{:else}<p class="ranking-empty">还没有可以发现的足迹。</p>{/if}
      </section>
    </div>

    <div class="report-rankings">
      <section><div class="section-heading"><div><h2>反复相遇的歌</h2></div><span>TOP 10</span></div>
        {#if !report.tracks.length}<p class="ranking-empty">这个周期还没有聆听记录。</p>{:else}<ol class="track-ranking">{#each report.tracks as row, i}<li><span class="rank-number">{String(i + 1).padStart(2, '0')}</span><div class="rank-copy"><strong title={row.track.name}>{row.track.name}</strong><small>{row.track.artists.join(' / ') || '未知歌手'}</small></div><div class="rank-time"><span>{listeningTime(row.milliseconds)}</span><small>{row.plays} 次</small></div></li>{/each}</ol>{/if}
      </section>
      <section><div class="section-heading"><div><h2>熟悉的声音</h2></div><span>TOP 5</span></div>
        {#if !report.artists.length}<p class="ranking-empty">听过的声音，会慢慢汇集在这里。</p>{:else}<ol class="artist-ranking">{#each report.artists as artist, i}<li><span class="rank-number">{String(i + 1).padStart(2, '0')}</span><div><strong>{artist.name}</strong><small>{listeningTime(artist.milliseconds)} · {artist.plays} 次</small><span class="artist-meter"><i style={`width:${artist.milliseconds / (report.artists[0]?.milliseconds || 1) * 100}%`}></i></span></div></li>{/each}</ol>{/if}
      </section>
    </div>
    {#if period === 'all' && archive && archive.legacy.playCount > 0}<aside class="legacy-report"><div><span class="eyebrow">早些时候</span><h2>历史估算</h2><p>旧版保留的最近 200 首历史快照，按歌曲长度估算；未并入上方真实统计。</p></div><div><strong>{archive.legacy.playCount} 次</strong><span>旧版播放记录</span></div><div><strong>{listeningTime(archive.legacy.totalDuration)}</strong><span>估算时长</span></div></aside>{/if}
    <footer><p>听满 30 秒计一次有效播放；不足 60 秒的歌曲，听满一半计次。短暂聆听仍累计时长。</p><p>记录仅保存在本机。清空最近播放不会删除本报告；合作歌曲会计入每位歌手的排行。</p><p>超过 {LISTENING_RETENTION_DAYS} 天的逐次播放记录会按天合并保存，时长与次数不变；时段分布只统计启用之后的数据。</p></footer>
  {/if}
</div>

<style>
  /* 学术报告版式：正文用打包字体（HarmonyOS Sans SC）400 字重 + 等宽数字对齐，
     只有报头的刊头与标题用衬线；分隔靠 1px 细线和留白，不用卡片投影。 */
  .listening-report {
    --serif: Georgia, 'Times New Roman', 'Songti SC', 'Noto Serif CJK SC', 'Source Han Serif SC', serif;
    --mono: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    max-width: 980px;
    margin: 0 auto;
    color: var(--text);
    font-variant-numeric: tabular-nums;
  }

  /* ── 报头：唯一使用衬线/等宽的地方 ── */
  .report-header { display: flex; align-items: flex-end; justify-content: space-between; gap: 28px; padding: 0 0 18px; border-bottom: 1px solid var(--border); }
  .kicker { margin: 0 0 6px; color: var(--text-tertiary); font-family: var(--mono); font-size: 10px; letter-spacing: .16em; }
  h1 { margin: 0; font-family: var(--serif); font-size: clamp(26px, 2.6vw, 34px); font-weight: 400; line-height: 1.2; }
  .subtitle { margin: 6px 0 0; color: var(--text-tertiary); font-size: 12px; }
  nav { display: flex; flex-shrink: 0; gap: 18px; }
  button { font: inherit; cursor: pointer; }
  nav button { position: relative; padding: 6px 0; border: 0; background: transparent; color: var(--text-tertiary); font-size: 12px; font-weight: 400; }
  nav button::after { content: ''; position: absolute; left: 0; right: 0; bottom: -1px; height: 1px; background: transparent; }
  nav button:hover { color: var(--text-secondary); }
  nav button.active { color: var(--text); }
  nav button.active::after { background: var(--accent); }
  button:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; }

  /* ── 摘要 ── */
  .report-hero { padding: 34px 0 26px; border-bottom: 1px solid var(--border); }
  .eyebrow { color: var(--accent); font-size: 11px; letter-spacing: .08em; }
  .hero-copy h2 { margin: 10px 0 0; font-size: clamp(32px, 4vw, 46px); font-weight: 400; line-height: 1.15; }
  .lede { margin: 12px 0 0; max-width: 52ch; color: var(--text-secondary); font-size: 14px; line-height: 1.75; }
  .report-numbers { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 6px 28px; margin: 30px 0 0; }
  .report-numbers div { padding-top: 8px; border-top: 1px solid var(--border); }
  .report-numbers dt { color: var(--text-tertiary); font-size: 11px; }
  .report-numbers dd { margin: 2px 0 0; font-size: clamp(24px, 3vw, 30px); font-weight: 400; line-height: 1.15; }
  .report-numbers small { margin-left: 4px; color: var(--text-tertiary); font-size: 12px; }

  /* ── 事实清单与排行 ── */
  .section-heading { display: flex; align-items: baseline; justify-content: space-between; gap: 12px; margin-bottom: 18px; }
  .section-heading h2 { margin: 0; font-size: 17px; font-weight: 400; }
  .section-heading > span { flex-shrink: 0; color: var(--text-tertiary); font-size: 11px; }
  .report-facts { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); gap: 0 40px; }
  .report-facts > section { min-width: 0; }
  .fact-list { margin: 0; padding: 0; }
  .fact-list > div { display: flex; align-items: baseline; justify-content: space-between; gap: 16px; padding: 11px 0; border-bottom: 1px solid var(--border); }
  .fact-list > div:last-child { border-bottom: 0; padding-bottom: 0; }
  .fact-list dt { flex-shrink: 0; color: var(--text-tertiary); font-size: 11px; }
  .fact-list dt small { display: block; margin-top: 2px; color: var(--text-tertiary); font-size: 10px; }
  .fact-list dd { margin: 0; min-width: 0; overflow: hidden; font-size: 13px; text-align: right; text-overflow: ellipsis; white-space: nowrap; }

  .report-rankings { display: grid; grid-template-columns: minmax(0, 1.4fr) minmax(0, 1fr); gap: 0 40px; padding: 26px 0; border-bottom: 1px solid var(--border); }
  .report-rankings > section { min-width: 0; }
  ol { padding: 0; margin: 0; list-style: none; }
  .track-ranking li { display: flex; align-items: center; gap: 14px; padding: 10px 0; border-bottom: 1px solid var(--border); }
  .track-ranking li:last-child { border-bottom: 0; }
  .rank-number { width: 22px; flex-shrink: 0; color: var(--text-tertiary); font-size: 11px; }
  .rank-copy { flex: 1; min-width: 0; }
  .rank-copy strong { display: block; overflow: hidden; font-size: 13px; font-weight: 400; line-height: 1.5; text-overflow: ellipsis; white-space: nowrap; }
  small { display: block; margin-top: 2px; color: var(--text-tertiary); font-size: 10px; }
  .rank-copy small { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .rank-time { flex-shrink: 0; max-width: 108px; color: var(--text-secondary); font-size: 11px; text-align: right; }
  .artist-ranking li { display: flex; align-items: center; gap: 14px; padding: 11px 0; border-bottom: 1px solid var(--border); }
  .artist-ranking li:last-child { border-bottom: 0; }
  .artist-ranking li > div { flex: 1; min-width: 0; }
  .artist-ranking strong { display: block; overflow: hidden; font-size: 13px; font-weight: 400; text-overflow: ellipsis; white-space: nowrap; }
  .artist-meter { display: block; height: 3px; margin-top: 8px; overflow: hidden; background: color-mix(in srgb, var(--text) 8%, transparent); border-radius: 2px; }
  .artist-meter i { display: block; height: 100%; background: color-mix(in srgb, var(--accent) 65%, transparent); }

  /* ── 旧版估算：脚注式，不抢正文 ── */
  .legacy-report { display: flex; align-items: baseline; gap: 32px; margin: 0; padding: 18px 0; border-bottom: 1px solid var(--border); }
  .legacy-report > div:first-child { flex: 1; }
  .legacy-report h2 { margin: 6px 0 4px; font-size: 15px; font-weight: 400; }
  .legacy-report p { margin: 0; }
  .legacy-report strong { font-size: 17px; font-weight: 400; }
  .legacy-report > div > span:not(.eyebrow) { display: block; margin-top: 4px; color: var(--text-tertiary); font-size: 10px; }

  footer { padding: 16px 0 8px; }
  footer p { margin: 4px 0; color: var(--text-tertiary); font-size: 11px; line-height: 1.8; }
  .ranking-empty, .report-empty { margin: 0; padding: 32px 0; color: var(--text-tertiary); font-size: 13px; }
  .report-blank { padding: 48px 0; }
  .report-blank h2 { margin: 0; font-size: 20px; font-weight: 400; }
  .report-blank p { margin: 8px 0 0; max-width: 46ch; color: var(--text-tertiary); font-size: 13px; line-height: 1.8; }
  .report-notice { display: flex; align-items: center; gap: 16px; margin: 16px 0 0; padding: 12px 0; border-top: 1px solid var(--border); border-bottom: 1px solid var(--border); color: var(--text-secondary); font-size: 12px; }
  .report-notice button { flex-shrink: 0; padding: 4px 12px; border: 1px solid var(--border); border-radius: var(--radius-xs); background: transparent; color: var(--text); font-size: 12px; }

  @media (max-width: 900px) {
    .report-facts, .report-rankings { grid-template-columns: minmax(0, 1fr); gap: 0; }
    .report-facts > section + section, .report-rankings > section + section { border-top: 1px solid var(--border); }
  }
  @media (max-width: 680px) {
    .report-header { flex-direction: column; align-items: stretch; gap: 12px; padding-bottom: 14px; }
    nav { gap: 22px; }
    nav button { padding: 10px 0; font-size: 14px; }
    .report-hero { padding: 22px 0 20px; }
    .hero-copy h2 { font-size: 32px; }
    .report-numbers { gap: 6px 18px; margin-top: 22px; }
    .report-numbers dd { font-size: 22px; }
    .fact-list > div { padding: 13px 0; }
    .fact-list dt { font-size: 12px; }
    .fact-list dd { max-width: 55%; font-size: 13px; }
    .track-ranking li, .artist-ranking li { padding: 12px 0; }
    .rank-copy strong, .artist-ranking strong { font-size: 14px; }
    small { font-size: 11px; }
    .rank-time { font-size: 12px; }
    .legacy-report { flex-wrap: wrap; gap: 12px 24px; }
    .legacy-report > div:first-child { flex-basis: 100%; }
  }
</style>
