<script lang="ts">
  import { onDestroy, onMount } from 'svelte'
  import { biliFavoriteChanges, dealBiliVideo, loadBiliMembership, type BiliMembership } from '../player/bilibili-library.ts'
  import { BILI_FOLDERS_CHANGE, hiddenBiliFolders } from '../player/bilibili-folders.ts'
  import { reducedMotion } from '../app/desktop-motion.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import MobileSheet from './ui/MobileSheet.svelte'
  import Icon from './ui/Icon.svelte'

  let { bvid, title, fromFolder, onChanged, onClose }: {
    bvid: string; title: string; fromFolder?: number; onChanged?: () => void; onClose: () => void
  } = $props()
  let folders = $state<BiliMembership[]>([])
  let hiddenFolders = $state<number[]>(hiddenBiliFolders())
  let selected = $state(new Set<number>())
  let moveTo = $state<number | null>(null)
  let loading = $state(true)
  let error = $state('')
  let applying = $state(false)
  let closing = $state(false)
  let closeTimer: ReturnType<typeof setTimeout> | undefined
  const heading = $derived(fromFolder ? '移动到 B 站收藏夹' : '管理 B 站收藏')
  const targets = $derived(folders.filter(folder => folder.id !== fromFolder && !hiddenFolders.includes(folder.id)))
  const changes = $derived(fromFolder
    ? moveTo === null ? { add: [], del: [] } : biliFavoriteChanges(folders, selected, { from: fromFolder, to: moveTo })
    : biliFavoriteChanges(folders, selected))
  const changed = $derived(changes.add.length + changes.del.length > 0)
  const panelClass = $derived(`mobile-choice-sheet bili-picker${closing ? ' is-closing' : ''}`)
  const backdropClass = $derived(`mobile-choice-backdrop bili-picker-backdrop${closing ? ' is-closing' : ''}`)
  async function load(): Promise<void> {
    loading = true; error = ''; folders = []; selected = new Set(); moveTo = null
    hiddenFolders = hiddenBiliFolders()
    const result = await loadBiliMembership(bvid)
    loading = false
    if (result.status === 'ok') {
      folders = result.value
      selected = new Set(folders.filter(folder => folder.selected).map(folder => folder.id))
      if (fromFolder && !selected.has(fromFolder)) error = '视频已不在原收藏夹中，请返回刷新'
    } else error = result.status === 'loggedOut' ? '请先在音源设置中登录 B 站' : result.message
  }
  onMount(() => {
    const syncHidden = () => { hiddenFolders = hiddenBiliFolders() }
    window.addEventListener(BILI_FOLDERS_CHANGE, syncHidden)
    void load()
    return () => window.removeEventListener(BILI_FOLDERS_CHANGE, syncHidden)
  })
  onDestroy(() => { if (closeTimer) clearTimeout(closeTimer) })
  function close(): void {
    if (applying || closing) return
    closing = true
    closeTimer = setTimeout(() => { closeTimer = undefined; onClose() }, reducedMotion() ? 0 : 200)
  }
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
    close()
  }
</script>

<MobileSheet title={heading} onClose={close} {panelClass} {backdropClass}>
  <div class="bili-picker-content">
    <header class="bili-picker-head"><h2>{heading}</h2><p>{title}</p></header>
    {#if error}
      <p role="alert" class="bili-picker-error">{error}</p>
    {:else if loading}
      <p class="bili-picker-status" role="status">正在读取 B 站收藏夹…</p>
    {:else if !targets.length}
      <p class="bili-picker-status">没有可用收藏夹。可在音源设置中管理收藏夹显示。</p>
    {:else}
      <div class="bili-picker-list" role="group" aria-label="收藏夹">
        {#each targets as folder (folder.id)}
          {@const active = fromFolder ? moveTo === folder.id : selected.has(folder.id)}
          <button class="bili-picker-row" type="button" disabled={applying || closing} aria-pressed={active} aria-label={`${folder.title}，${folder.count} 项${active ? '，已选中' : ''}`} onclick={() => toggle(folder.id)}>
            <span class="bili-picker-cover"><Icon name="folder" size={19} /></span>
            <span class="bili-picker-copy"><strong>{folder.title}</strong><small>{folder.count} 项{folder.selected ? ' · 已收藏' : ''}</small></span>
            <span class="bili-picker-mark" class:selected={active}><Icon name={active ? 'check' : 'add'} size={15} /></span>
          </button>
        {/each}
      </div>
    {/if}
    <div class="bili-picker-actions">
      <button type="button" class="bili-picker-refresh" disabled={loading || applying || closing} onclick={() => void load()}>刷新</button>
      <button type="button" class="bili-picker-save" disabled={loading || applying || closing || !changed} onclick={() => void apply()}>{applying ? '保存中…' : fromFolder ? '确认移动' : '保存收藏'}</button>
    </div>
  </div>
</MobileSheet>

<style>
  .bili-picker-content { display: flex; flex-direction: column; flex: 1; min-height: 0; max-height: min(72dvh, 560px); overflow: hidden; }
  .bili-picker-head { flex: none; padding: 18px 20px 12px; min-width: 0; }
  h2 { margin: 0; color: var(--text); font-size: 18px; font-weight: 700; line-height: 1.3; }
  .bili-picker-head p { margin: 5px 0 0; color: var(--text-secondary); font-size: 12.5px; line-height: 1.45; display: -webkit-box; -webkit-line-clamp: 2; line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; overflow-wrap: anywhere; }
  .bili-picker-error { flex: none; margin: 0 16px 10px; padding: 10px 12px; border: 1px solid color-mix(in srgb, var(--danger) 22%, transparent); border-radius: var(--radius-md); background: color-mix(in srgb, var(--danger) 9%, transparent); color: var(--danger); font-size: 12.5px; line-height: 1.45; }
  .bili-picker-status { margin: 0; padding: 30px 20px; color: var(--text-secondary); font-size: 13px; text-align: center; }
  .bili-picker-list { flex: 1; min-height: 0; display: grid; gap: 2px; align-content: start; padding: 0 10px 8px; overflow-y: auto; overscroll-behavior: contain; }
  .bili-picker-row { display: flex; align-items: center; gap: 12px; width: 100%; min-height: 60px; padding: 9px 10px; border: 1px solid transparent; border-radius: var(--radius-md); background: transparent; color: var(--text); text-align: left; cursor: pointer; transition: background-color .16s var(--ease-out), border-color .16s var(--ease-out), transform .18s var(--ease-out); }
  .bili-picker-row:hover { background: var(--bg-hover); }
  .bili-picker-row:active:not(:disabled) { transform: scale(.985); }
  .bili-picker-row:disabled { opacity: .55; cursor: default; }
  .bili-picker-row[aria-pressed="true"] { border-color: color-mix(in srgb, var(--accent) 22%, transparent); background: color-mix(in srgb, var(--accent) 9%, transparent); }
  .bili-picker-cover { display: grid; place-items: center; flex: none; width: 44px; height: 44px; overflow: hidden; border: 1px solid var(--border); border-radius: var(--radius-sm); background: color-mix(in srgb, var(--accent) 8%, var(--bg-surface)); color: var(--text-secondary); }
  .bili-picker-row[aria-pressed="true"] .bili-picker-cover { border-color: color-mix(in srgb, var(--accent) 24%, transparent); background: color-mix(in srgb, var(--accent) 12%, var(--bg-surface)); color: var(--accent); }
  .bili-picker-copy { flex: 1; min-width: 0; display: grid; gap: 3px; }
  .bili-picker-copy strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 14px; line-height: 1.35; font-weight: 500; }
  .bili-picker-copy small { color: var(--text-secondary); font-size: 12px; line-height: 1.3; font-variant-numeric: tabular-nums; }
  .bili-picker-mark { display: grid; place-items: center; flex: none; width: 28px; height: 28px; border: 1px solid var(--border); border-radius: 50%; background: var(--bg-surface); color: var(--text-tertiary); transition: background-color .16s var(--ease-out), border-color .16s var(--ease-out), color .16s var(--ease-out), transform .22s cubic-bezier(.34, 1.56, .64, 1); }
  .bili-picker-mark.selected { border-color: var(--accent); background: var(--accent); color: #fff; transform: scale(1.04); }
  .bili-picker-actions { display: flex; flex: none; align-items: center; justify-content: flex-end; gap: 8px; padding: 12px 16px calc(14px + env(safe-area-inset-bottom)); border-top: 1px solid var(--border); background: color-mix(in srgb, var(--bg-elevated) 46%, transparent); }
  .bili-picker-actions button { min-height: 38px; padding: 0 18px; border: 0; border-radius: 999px; font: inherit; font-size: 13px; font-weight: 500; cursor: pointer; transition: background-color .16s ease, transform .18s var(--ease-out), opacity .16s ease; }
  .bili-picker-actions button:active:not(:disabled) { transform: scale(.96); }
  .bili-picker-actions button:disabled { opacity: .45; cursor: default; }
  .bili-picker-actions button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .bili-picker-refresh { background: transparent; color: var(--accent); }
  .bili-picker-refresh:hover:not(:disabled) { background: var(--accent-bg); }
  .bili-picker-save { background: var(--accent); color: #fff; font-weight: 500; box-shadow: 0 4px 12px color-mix(in srgb, var(--accent) 24%, transparent); }
  .bili-picker-save:hover:not(:disabled) { background: var(--accent-hover); }
  @media (prefers-reduced-motion: reduce) {
    .bili-picker-row, .bili-picker-mark, .bili-picker-actions button { transition: none; }
    .bili-picker-row:active:not(:disabled), .bili-picker-actions button:active:not(:disabled) { transform: none; }
  }
</style>
