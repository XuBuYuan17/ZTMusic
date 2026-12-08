<script module lang="ts">
  // Keep the capture controls and stopped report alive when Settings is unmounted.
  const captureUi = $state({report:'',copyStatus:'',busy:false,backendAvailable:false,backendStatus:''})
</script>

<script lang="ts">
  import { onMount } from 'svelte'
  import { invoke } from '@tauri-apps/api/core'
  import { isTauriRuntime, isAndroidRuntime } from '../utils/runtime.ts'
  import { playbackDiagnostics } from '../player/playback-diagnostics.ts'
  let snapshot = $state(playbackDiagnostics.snapshot())
  const nativeBackend = isTauriRuntime()
  let latest = $derived(snapshot.attempts[0])
  onMount(() => playbackDiagnostics.subscribe(value => { snapshot = value }))
  async function capture(action: 'start' | 'stop' | 'snapshot' | 'clear'): Promise<unknown> {
    if (!nativeBackend) return null
    try { return await invoke('playback_capture',{action}) }
    catch { captureUi.backendStatus='后端抓取不可用，报告仅包含前端观测'; return null }
  }
  async function toggle(): Promise<void> {
    if(captureUi.busy)return
    captureUi.busy=true
    captureUi.copyStatus=''
    try {
      if(playbackDiagnostics.isEnabled()) {
        const frontend=playbackDiagnostics.snapshot()
        playbackDiagnostics.setEnabled(false)
        const backend=captureUi.backendAvailable?await capture('stop'):null
        captureUi.report=JSON.stringify({schemaVersion:2,frontend,backend},null,2)
      } else {
        captureUi.report=''; captureUi.backendStatus=''
        captureUi.backendAvailable=!!(await capture('start'))
        if(!nativeBackend)captureUi.backendStatus='浏览器模式：仅记录前端'
        else if(isAndroidRuntime() && captureUi.backendAvailable)captureUi.backendStatus='Android 原生播放链仅记录前端状态；Rust B 站诊断适用于 Rust 请求，不包含 Media3 内部日志'
        playbackDiagnostics.setEnabled(true)
      }
    } finally {captureUi.busy=false}
  }
  async function clear(): Promise<void> {
    if(captureUi.busy)return
    captureUi.busy=true
    playbackDiagnostics.clear()
    captureUi.report=''; captureUi.copyStatus=''
    try {
      if(captureUi.backendAvailable) {
        const result=await capture(playbackDiagnostics.isEnabled()?'start':'clear')
        captureUi.backendAvailable=!!result
      }
    } finally {captureUi.busy=false}
  }
  async function copy(): Promise<void> {
    if(captureUi.busy)return
    captureUi.busy=true
    try {
      if(playbackDiagnostics.isEnabled()) {
        const frontend=playbackDiagnostics.snapshot()
        const backend=captureUi.backendAvailable?await capture('snapshot'):null
        captureUi.report=JSON.stringify({schemaVersion:2,frontend,backend},null,2)
      }
      if(!captureUi.report)return
      try { await navigator.clipboard.writeText(captureUi.report); captureUi.copyStatus = '已复制' }
      catch { captureUi.copyStatus = '剪贴板不可用，请手动复制下方报告' }
    } finally {captureUi.busy=false}
  }
  function ms(value: number | null): string { return value === null ? '—' : value + ' ms' }
</script>

<section class="diagnostics" aria-label="播放诊断">
  <div class="heading">
    <div><strong>播放诊断</strong><p>手动开始，复现故障后停止并复制。记录前端状态与 Rust B 站解析、CDN 诊断；包含公开 BV 号，不含账号、Cookie、完整音源地址或原始响应。</p></div>
    <button type="button" class="action" disabled={captureUi.busy} aria-pressed={snapshot.enabled} onclick={toggle}>{snapshot.enabled ? '停止抓取' : '开始抓取'}</button>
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

    {:else}
      <p>请点播一首歌曲以开始记录。保留最近 24 次点播，不记录启用前的播放。</p>
    {/if}
  {/if}
  {#if captureUi.backendStatus}<p role="status">{captureUi.backendStatus}</p>{/if}
  {#if snapshot.enabled || captureUi.report}
    <div class="actions">
      <button type="button" class="action" disabled={captureUi.busy} onclick={copy}>复制完整诊断报告</button>
      <button type="button" class="action" disabled={captureUi.busy} onclick={clear}>清空记录</button>
    </div>
  {/if}
  {#if captureUi.copyStatus}<p role="status">{captureUi.copyStatus}</p>{/if}
  {#if captureUi.report}<textarea readonly aria-label="脱敏诊断报告" rows="6" value={captureUi.report}></textarea>{/if}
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
