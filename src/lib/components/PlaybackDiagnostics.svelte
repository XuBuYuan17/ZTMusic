<script lang="ts">
  import { onMount } from 'svelte'
  import { playbackDiagnostics } from '../player/playback-diagnostics.ts'
  let snapshot = $state(playbackDiagnostics.snapshot())
  let report = $state('')
  let copyStatus = $state('')
  let latest = $derived(snapshot.attempts[0])
  onMount(() => playbackDiagnostics.subscribe(value => { snapshot = value }))
  function toggle(): void {
    playbackDiagnostics.setEnabled(!snapshot.enabled)
    report = ''; copyStatus = ''
  }
  function clear(): void {
    playbackDiagnostics.clear()
    report = ''; copyStatus = ''
  }
  async function copy(): Promise<void> {
    const content = playbackDiagnostics.report()
    report = content
    try { await navigator.clipboard.writeText(content); copyStatus = '已复制' }
    catch { copyStatus = '剪贴板不可用，请手动复制下方报告' }
  }
  function ms(value: number | null): string { return value === null ? '—' : value + ' ms' }
</script>

<section class="diagnostics" aria-label="播放诊断">
  <div class="heading">
    <div><strong>播放诊断</strong><p>仅在当前会话记录；关闭即清除。不记录歌曲名、账号、Cookie、地址或原始错误。</p></div>
    <button type="button" class="action" aria-pressed={snapshot.enabled} onclick={toggle}>{snapshot.enabled ? '关闭' : '开启'}</button>
  </div>
  {#if snapshot.enabled}
    {#if latest}
      <p class="meta">{latest.engine === 'android-native' ? 'Android 原生状态观测' : 'Web / 桌面播放引擎'} · {latest.source}{latest.route ? ' → ' + latest.route : ''} · 第 {latest.attempt} 次</p>
      <div class="metrics">
        <div><span>音源解析</span><strong>{ms(latest.resolveMs)}</strong></div>
        <div><span>可播放状态</span><strong>{ms(latest.readyMs)}</strong></div>
        <div><span>观察到播放</span><strong>{ms(latest.playingMs)}</strong></div>
        <div><span>失败 / 回退</span><strong>{latest.failures} / {latest.fallbacks}</strong></div>
      </div>
      <p>时间为点播后的观测耗时，Android 包含 WebView 通信延迟；不是实际音频首帧或 CDN 延迟。</p>
      <details><summary>最近 {latest.events.length} 条事件</summary>
        <ol>{#each latest.events as event}<li><span>{event.event}</span><span>{event.elapsedMs} ms</span></li>{/each}</ol>
      </details>
      <div class="actions">
        <button type="button" class="action" onclick={copy}>复制诊断报告</button>
        <button type="button" class="action" onclick={clear}>清空记录</button>
      </div>
      {#if copyStatus}<p role="status">{copyStatus}</p>{/if}
      {#if report}<textarea readonly aria-label="脱敏诊断报告" rows="6" value={report}></textarea>{/if}
    {:else}
      <p>请点播一首歌曲以开始记录。保留最近 24 次点播，不记录启用前的播放。</p>
    {/if}
  {/if}
</section>

<style>
  .diagnostics { display: grid; gap: 12px; padding: 16px; border-top: 1px solid var(--border); min-width: 0; }
  .heading { display: flex; justify-content: space-between; align-items: center; gap: 12px; }
  p { color: var(--text-secondary); font-size: .8125rem; line-height: 1.5; margin: 4px 0 0; }
  .meta { overflow-wrap: anywhere; }
  .metrics { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
  .metrics div { display: grid; gap: 6px; padding: 12px; border: 1px solid var(--border); border-radius: var(--radius-md); }
  .metrics span, summary { font-size: .8125rem; color: var(--text-secondary); }
  .metrics strong { font-size: 1rem; font-variant-numeric: tabular-nums; }
  .actions { display: flex; flex-wrap: wrap; gap: 8px; }
  .action { font: inherit; min-height: 44px; padding: 6px 12px; border: 1px solid var(--border); border-radius: var(--radius-sm); background: transparent; color: var(--md-primary, var(--accent)); cursor: pointer; }
  .action:focus-visible, summary:focus-visible { outline: 2px solid var(--md-primary, var(--accent)); }
  ol { padding: 0; list-style: none; margin: 8px 0 0; }
  li { display: flex; justify-content: space-between; gap: 8px; padding: 5px 0; font-size: .8125rem; font-variant-numeric: tabular-nums; }
  textarea { box-sizing: border-box; width: 100%; background: transparent; color: var(--text); border: 1px solid var(--border); border-radius: var(--radius-sm); padding: 8px; resize: vertical; }
</style>
