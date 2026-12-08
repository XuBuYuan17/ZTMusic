<script lang="ts">
  import { onMount } from 'svelte'
  import { biliFavoriteChanges, dealBiliVideo, loadBiliMembership, type BiliMembership } from '../player/bilibili-library.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import MobileSheet from './ui/MobileSheet.svelte'
  import Icon from './ui/Icon.svelte'

  let { bvid, title, fromFolder, onChanged, onClose }: {
    bvid: string; title: string; fromFolder?: number; onChanged?: () => void; onClose: () => void
  } = $props()
  let folders = $state<BiliMembership[]>([])
  let selected = $state(new Set<number>())
  let moveTo = $state<number | null>(null)
  let loading = $state(true)
  let error = $state('')
  let applying = $state(false)
  const heading = $derived(fromFolder ? '移动到 B 站收藏夹' : '管理 B 站收藏')
  const targets = $derived(folders.filter(folder => folder.id !== fromFolder))
  const changes = $derived(fromFolder
    ? moveTo === null ? { add: [], del: [] } : biliFavoriteChanges(folders, selected, { from: fromFolder, to: moveTo })
    : biliFavoriteChanges(folders, selected))
  const changed = $derived(changes.add.length + changes.del.length > 0)
  async function load(): Promise<void> {
    loading = true; error = ''; folders = []; selected = new Set(); moveTo = null
    const result = await loadBiliMembership(bvid)
    loading = false
    if (result.status === 'ok') {
      folders = result.value
      selected = new Set(folders.filter(folder => folder.selected).map(folder => folder.id))
      if (fromFolder && !selected.has(fromFolder)) error = '视频已不在原收藏夹中，请返回刷新'
    } else error = result.status === 'loggedOut' ? '请先在音源设置中登录 B 站' : result.message
  }
  onMount(() => { void load() })
  function close(): void { if (!applying) onClose() }
  function toggle(id: number): void {
    if (fromFolder) { moveTo = id; return }
    const next = new Set(selected)
    if (next.has(id)) next.delete(id); else next.add(id)
    selected = next
  }
  async function apply(): Promise<void> {
    if (applying || !changed) return
    if (changes.add.length > 20 || changes.del.length > 20) { error = '单次最多加入或移出各 20 个收藏夹'; return }
    applying = true; error = ''
    const result = await dealBiliVideo(bvid, changes.add, changes.del)
    applying = false
    if (!result.ok) { error = result.message; return }
    toast.success(fromFolder ? '已移动到 B 站收藏夹' : '已更新 B 站收藏')
    onChanged?.()
    onClose()
  }
</script>

<MobileSheet title={heading} onClose={close} desktopCentered panelClass="mobile-choice-sheet bili-picker">
  <div class="bili-picker-content">
    <header><h2>{heading}</h2><p>{title}</p></header>
    {#if error}<p role="alert" class="bili-picker-error">{error}</p>{/if}
    {#if loading}<p role="status">正在读取 B 站收藏夹…</p>
    {:else if !targets.length}<p>没有可用收藏夹。可先在音源设置中创建收藏夹。</p>
    {:else}
      {#each targets as folder (folder.id)}
        <button class="bili-picker-row" type="button" disabled={applying} aria-pressed={fromFolder ? moveTo === folder.id : selected.has(folder.id)} onclick={() => toggle(folder.id)}>
          <span class="bili-picker-cover"><Icon name="folder" size={20} /></span>
          <span class="bili-picker-copy"><strong>{folder.title}</strong><small>{folder.count} 项{folder.selected ? ' · 已收藏' : ''}</small></span>
          <Icon name={(fromFolder ? moveTo === folder.id : selected.has(folder.id)) ? 'check' : 'add'} size={20} />
        </button>
      {/each}
    {/if}
    <div class="bili-picker-actions">
      <button type="button" class="bili-picker-refresh" disabled={loading || applying} onclick={() => void load()}>刷新</button>
      <button type="button" class="bili-picker-save" disabled={loading || applying || !changed} onclick={() => void apply()}>{applying ? '保存中…' : fromFolder ? '确认移动' : '保存收藏'}</button>
    </div>
  </div>
</MobileSheet>

<style>
  .bili-picker-content { display: grid; gap: 6px; padding: 16px; max-height: min(65dvh, 460px); overflow-y: auto; }
  header { padding: 4px 4px 10px; min-width: 0; }
  h2 { margin: 0; font-size: 18px; font-weight: 700; }
  p { margin: 4px 0; color: var(--text-secondary); font-size: 13px; overflow-wrap: anywhere; }
  .bili-picker-error { color: var(--danger); }
  .bili-picker-row { display: flex; align-items: center; gap: 12px; padding: 8px; min-height: 56px; border: 0; border-radius: var(--radius-md); background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .bili-picker-row:hover { background: var(--bg-hover); }
  .bili-picker-row:disabled { opacity: .6; cursor: default; }
  .bili-picker-cover { display: grid; place-items: center; flex: none; width: 42px; height: 42px; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-elevated); }
  .bili-picker-row[aria-pressed="true"] { color: var(--accent); background: var(--accent-bg); }
  .bili-picker-copy { flex: 1; min-width: 0; display: grid; gap: 3px; }
  .bili-picker-copy strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-weight: 500; }
  small { color: var(--text-secondary); font-size: 12px; }
  .bili-picker-actions { display: flex; gap: 10px; justify-content: flex-end; padding-top: 8px; }
  .bili-picker-save { border: 0; border-radius: var(--radius-md); background: var(--accent); color: #fff; padding: 0 18px; min-height: 38px; cursor: pointer; }
  .bili-picker-save:disabled { opacity: .5; cursor: default; }
  .bili-picker-refresh { border: 0; background: transparent; color: var(--accent); min-height: 38px; cursor: pointer; }
</style>
