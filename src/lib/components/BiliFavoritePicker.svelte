<script lang="ts">
  import { onMount } from 'svelte'
  import { biliCover, dealBiliVideo, loadBiliFolders, type BiliFolder } from '../player/bilibili-library.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import MobileSheet from './ui/MobileSheet.svelte'
  import Icon from './ui/Icon.svelte'

  let { bvid, title, fromFolder, onChanged, onClose }: {
    bvid: string; title: string; fromFolder?: number; onChanged?: () => void; onClose: () => void
  } = $props()
  let folders = $state<BiliFolder[]>([])
  let loading = $state(true)
  let error = $state('')
  let applying = $state<number | null>(null)
  const heading = $derived(fromFolder ? '移动到 B 站收藏夹' : '添加到 B 站收藏夹')
  const targets = $derived(folders.filter(folder => folder.id !== fromFolder))
  async function load(): Promise<void> {
    loading = true; error = ''
    const result = await loadBiliFolders()
    loading = false
    if (result.status === 'ok') folders = result.value
    else error = result.status === 'loggedOut' ? '请先在音源设置中登录 B 站' : result.message
  }
  onMount(() => { void load() })
  function close(): void { if (applying === null) onClose() }
  async function apply(folder: BiliFolder): Promise<void> {
    if (applying !== null) return
    applying = folder.id; error = ''
    const result = await dealBiliVideo(bvid, [folder.id], fromFolder ? [fromFolder] : [])
    applying = null
    if (!result.ok) { error = result.message; return }
    toast.success(fromFolder ? '已移动到 B 站收藏夹' : '已加入 B 站收藏夹')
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
        <button class="bili-picker-row" type="button" disabled={applying !== null} onclick={() => void apply(folder)}>
          <span class="bili-picker-cover">{#if biliCover(folder.cover)}<img src={biliCover(folder.cover)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<Icon name="folder" size={20} />{/if}</span>
          <span class="bili-picker-copy"><strong>{folder.title}</strong><small>{applying === folder.id ? '处理中…' : folder.count + ' 项'}</small></span>
          <Icon name="chevron-right" size={16} />
        </button>
      {/each}
    {/if}
    <button type="button" class="bili-picker-refresh" disabled={loading || applying !== null} onclick={() => void load()}>重新读取收藏夹</button>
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
  .bili-picker-cover img { width: 100%; height: 100%; object-fit: cover; }
  .bili-picker-copy { flex: 1; min-width: 0; display: grid; gap: 3px; }
  .bili-picker-copy strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-weight: 500; }
  small { color: var(--text-secondary); font-size: 12px; }
  .bili-picker-refresh { border: 0; background: transparent; color: var(--accent); min-height: 38px; cursor: pointer; }
</style>
