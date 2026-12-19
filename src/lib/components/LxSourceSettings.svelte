<script lang="ts">
  import { loadLxSources, removeLxSource, saveLxSource, selectLxSource, setLxSourceEnabled, setLxSourceHosts, type LxSourceConfig, type LxSourceRecord } from '../player/lx-sources.ts'
  import { downloadLxScript, initializeWebLxSource, parseAllowedLxHosts } from '../player/lx-web-runtime.ts'
  import { parseLxScriptInfo } from '../player/lx-protocol.ts'
  import { getBooleanSetting } from '../utils/settings.ts'
  import { createTimeoutSignal } from '../utils/timeout-signal.ts'
  import { createUuid } from '../utils/uuid.ts'
  import ToggleSwitch from './ui/ToggleSwitch.svelte'

  let config = $state<LxSourceConfig>({ sources: [], selectedId: null })
  let sourceUrl = $state('')
  let domains = $state('')
  let status = $state('')
  let busy = $state(false)
  let editingId = $state<string | null>(null)
  let editedDomains = $state('')
  let enabled = $state(getBooleanSetting('lx_sources_enabled', 'false'))
  try { config = loadLxSources() } catch (error) { status = error instanceof Error ? error.message : '读取音源失败' }

  async function importSource(existing?: LxSourceRecord): Promise<void> {
    if (busy) return
    busy = true; status = ''
    try {
      const url = existing?.url || sourceUrl.trim()
      const allowedHosts = existing?.allowedHosts || parseAllowedLxHosts(domains)
      const timeout = createTimeoutSignal(15000)
      let script: string
      try { script = await downloadLxScript(url, timeout.signal) }
      finally { timeout.clear() }
      const candidate: LxSourceRecord = { id: existing?.id || createUuid(), url, script, info: parseLxScriptInfo(script), declarations: {}, enabled: false, allowedHosts }
      const declarations = await initializeWebLxSource(candidate)
      config = saveLxSource({ id: candidate.id, url, script, initialization: { sources: declarations }, allowedHosts, activate: !existing })
      if (!existing) {
        sourceUrl = ''; domains = ''
      }
      status = existing ? '音源已更新' : '音源已导入并设为当前音源'
    } catch (error) { status = error instanceof Error ? error.message : '导入失败' }
    finally { busy = false }
  }

  function act(operation: () => LxSourceConfig): void {
    status = ''
    try { config = operation() } catch (error) { status = error instanceof Error ? error.message : '操作失败' }
  }

  function toggle(): void {
    try {
      localStorage.setItem('lx_sources_enabled', enabled ? 'false' : 'true')
      enabled = !enabled
      status = ''
    } catch { status = '开关保存失败，请检查存储空间' }
  }
</script>

<section class="lx-sources" aria-labelledby="lx-source-heading">
  <div class="lx-heading"><div><h3 id="lx-source-heading">落雪自定义音源</h3><small>默认关闭，仅在网页端可用</small></div><ToggleSwitch label="启用落雪自定义音源" checked={enabled} onToggle={toggle} /></div>
  {#if enabled}
  <p>选择当前音源后，网易云在线播放会优先使用该源；解析失败时会尝试网易云原曲。网页需要音源脚本和接口允许跨域访问。</p>
  <form onsubmit={(event) => { event.preventDefault(); void importSource() }}>
    <label>音源脚本 URL<input type="url" required bind:value={sourceUrl} placeholder="https://example.com/source.js" /></label>
    <label>额外允许的接口域名<input bind:value={domains} placeholder="api.example.com，多个域名用逗号分隔" /></label>
    <small>脚本 URL 的域名自动允许。浏览器无法核验域名实际解析的地址，请只填写你信任的域名，不要填写路径或密钥。</small>
    <button type="submit" disabled={busy || !sourceUrl.trim()}>{busy ? '正在导入…' : '导入音源'}</button>
  </form>
  {#each config.sources as source (source.id)}
    <div class="lx-row">
      <div class="lx-copy">
        <strong>{source.info.name} {source.info.version}</strong>
        <span>音源声明：{Object.entries(source.declarations).map(([platform, value]) => `${platform}: ${value?.qualitys.join(' / ') || '无'}`).join(' · ')}</span>
        <small>{config.selectedId === source.id ? '当前音源' : source.enabled ? '已启用' : '已停用'}</small>
      </div>
      <div class="lx-actions">
        <button type="button" disabled={busy || !source.enabled || config.selectedId === source.id} onclick={() => act(() => selectLxSource(source.id))}>设为当前</button>
        <button type="button" disabled={busy} onclick={() => act(() => setLxSourceEnabled(source.id, !source.enabled))}>{source.enabled ? '停用' : '启用'}</button>
        <button type="button" disabled={busy} onclick={() => void importSource(source)}>更新</button>
        <button type="button" disabled={busy} aria-expanded={editingId === source.id} onclick={() => { editingId = editingId === source.id ? null : source.id; editedDomains = source.allowedHosts.join(', ') }}>接口域名</button>
        <button type="button" disabled={busy} onclick={() => act(() => removeLxSource(source.id))}>移除</button>
      </div>
      {#if editingId === source.id}
        <div class="lx-hosts">
          <label>额外允许的接口域名<input bind:value={editedDomains} placeholder="api.example.com，多个域名用逗号分隔" /></label>
          <button type="button" onclick={() => act(() => { const next = setLxSourceHosts(source.id, parseAllowedLxHosts(editedDomains)); editingId = null; return next })}>保存域名</button>
        </div>
      {/if}
    </div>
  {/each}
  {/if}
  {#if status}<p role="status" aria-live="polite">{status}</p>{/if}
</section>

<style>
  .lx-sources { display: grid; gap: 10px; padding: 14px; color: var(--text); }
  .lx-heading { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  h3, p { margin: 0; }
  h3 { font-size: 14px; }
  p, small, .lx-copy span { color: var(--text-secondary); font-size: 12px; line-height: 1.5; overflow-wrap: anywhere; }
  form, label, .lx-copy { display: grid; gap: 6px; }
  label { font-size: 12px; color: var(--text-secondary); }
  input { box-sizing: border-box; width: 100%; min-height: 38px; padding: 8px; border: 1px solid var(--border); border-radius: var(--radius-sm); color: var(--text); background: var(--bg); font: inherit; }
  button { min-height: 38px; padding: 0 10px; border: 0; border-radius: var(--radius-sm); color: var(--accent); background: var(--accent-bg); font: inherit; cursor: pointer; }
  button:disabled { opacity: .5; cursor: default; }
  form > button { justify-self: start; }
  .lx-row { display: flex; flex-wrap: wrap; justify-content: space-between; gap: 12px; padding: 12px 0; border-top: 1px solid var(--border); }
  .lx-copy { min-width: 0; }
  .lx-actions { display: flex; flex-wrap: wrap; gap: 6px; }
  .lx-hosts { flex-basis: 100%; display: grid; gap: 6px; }
  .lx-hosts button { justify-self: start; }
</style>
