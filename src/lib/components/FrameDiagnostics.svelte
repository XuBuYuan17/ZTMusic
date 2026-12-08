<script lang="ts">
  import { onMount } from 'svelte'
  import { frameDiagnostics, type StopReason } from '../app/frame-diagnostics.ts'
  let snapshot = $state(frameDiagnostics.snapshot())
  let copyStatus = $state('')
  let exportText = $state('')
  const reasons: Record<StopReason, string> = { completed: '采样完成', manual: '手动结束', hidden: '进入后台，提前结束', limit: '达到采样上限' }
  onMount(() => frameDiagnostics.subscribe(value => { snapshot = value }))
  function start(): void {
    copyStatus = frameDiagnostics.start() ? '' : '无法开始采样，请保持应用在前台。'
    exportText = ''
  }
  function clear(): void { frameDiagnostics.clear(); exportText = ''; copyStatus = '' }
  async function copy(): Promise<void> {
    if (!snapshot.report) return
    exportText = JSON.stringify(snapshot.report, null, 2)
    try { await navigator.clipboard.writeText(exportText); copyStatus = '已复制' }
    catch { copyStatus = '剪贴板不可用，请手动复制下方报告' }
  }
  function ms(n: number | null): string { return n === null ? '—' : n + ' ms' }
</script>
<section class="frames" aria-label="界面性能采样">
  <strong>界面性能采样</strong>
  <p>点击开始后，在 20 秒内离开设置并复现卡顿，再返回查看结果。仅采集前台 WebView 的 rAF 回调间隔，不代表屏幕实际渲染帧率或 GPU 耗时。</p>
  <div class="actions">
    {#if snapshot.running}
      <button type="button" onclick={() => frameDiagnostics.stop()}>结束采样</button>
      <span role="status">采样中 · 可离开设置</span>
    {:else}
      <button type="button" onclick={start}>开始 20 秒采样</button>
      {#if snapshot.report}<button type="button" onclick={clear}>清除结果</button>{/if}
    {/if}
  </div>
  {#if snapshot.report}
    {@const r = snapshot.report}
    <p>{reasons[r.reason]} · {(r.durationMs / 1000).toFixed(1)} 秒 · {r.stats.intervals} 个帧间隔</p>
    <div class="metrics">
      <div><span>平均回调频率</span><strong>{r.stats.meanHz === null ? '—' : r.stats.meanHz + ' Hz'}</strong></div>
      <div><span>中位间隔</span><strong>{ms(r.stats.medianMs)}</strong></div>
      <div><span>P95 帧间隔</span><strong>{ms(r.stats.p95Ms)}</strong></div>
      <div><span>最长间隔</span><strong>{ms(r.stats.maxMs)}</strong></div>
      <div><span>超过 25 ms</span><strong>{r.stats.over25Ms}</strong></div>
      <div><span>超过 50 / 100 ms</span><strong>{r.stats.over50Ms} / {r.stats.over100Ms}</strong></div>
    </div>
    <p>固定阈值用于发现明显卡顿，不是掉帧数量。高刷新率设备需结合中位间隔判断。</p>
    <details><summary>分交互性能（{r.interactions.length}）</summary>
      <p>每次操作之后最多观察 800 ms，遇到下一次操作提前结束。按回调结束时间统计，不等于该动画自身的耗时。</p>
      <ol>{#each r.interactions as item}<li><span>{item.label} · {item.durationMs} ms · {item.stats.intervals} 个间隔</span><span>P95 {ms(item.stats.p95Ms)} / &gt;50ms {item.stats.over50Ms}</span></li>{/each}</ol>
    </details>
    <details><summary>交互时间标记（{r.markers.length}）</summary>
      <ol>{#each r.markers as mark}<li><span>{mark.label}</span><span>{mark.elapsedMs} ms</span></li>{/each}</ol>
    </details>
    <details><summary>慢帧间隔（最多 100 条）</summary>
      <ol>{#each r.slowIntervals as frame}<li><span>{frame.elapsedMs} ms 时</span><span>{frame.intervalMs} ms</span></li>{/each}</ol>
    </details>
    <div class="actions"><button type="button" onclick={copy}>复制性能报告</button></div>
    {#if exportText}<textarea readonly rows="6" aria-label="性能报告" value={exportText}></textarea>{/if}
  {/if}
  {#if copyStatus}<p role="status">{copyStatus}</p>{/if}
</section>
<style>
  .frames { display: grid; gap: 12px; padding: 16px; min-width: 0; border-top: 1px solid var(--border); }
  p, summary, .metrics span, .actions span { margin: 0; color: var(--text-secondary); font-size: .8125rem; line-height: 1.5; }
  .actions { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }
  button { font: inherit; min-height: 44px; padding: 6px 12px; border: 1px solid var(--border); border-radius: var(--radius-sm); background: transparent; color: var(--md-primary, var(--accent)); cursor: pointer; }
  button:focus-visible, summary:focus-visible { outline: 2px solid var(--md-primary, var(--accent)); }
  .metrics { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
  .metrics div { display: grid; gap: 6px; padding: 12px; border: 1px solid var(--border); border-radius: var(--radius-md); }
  .metrics strong, li { font-variant-numeric: tabular-nums; }
  ol { list-style: none; margin: 8px 0 0; padding: 0; }
  li { display: flex; justify-content: space-between; gap: 8px; padding: 5px 0; font-size: .8125rem; }
  textarea { box-sizing: border-box; width: 100%; background: transparent; color: var(--text); border: 1px solid var(--border); border-radius: var(--radius-sm); padding: 8px; resize: vertical; }
</style>
