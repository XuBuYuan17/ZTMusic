<script lang="ts">
  import { onMount } from 'svelte'
  import { dialogFocus, desktopFeedback } from '../app/desktop-motion.ts'
  import { editBiliFolder, loadBiliFolderInfo, type BiliFolderInfo } from '../player/bilibili-library.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import { playlistPortal } from './PlaylistActionSheet.svelte'

  let { folder, onClose, onSaved }: { folder: number; onClose: () => void; onSaved?: () => void } = $props()
  let original = $state<BiliFolderInfo | null>(null)
  let title = $state('')
  let intro = $state('')
  let privacy = $state(false)
  let loading = $state(true)
  let busy = $state(false)
  let error = $state('')
  const changed = $derived(!!original && (title.trim() !== original.title || intro !== original.intro || privacy !== original.privacy))

  async function load(): Promise<void> {
    loading = true; error = ''; original = null
    const result = await loadBiliFolderInfo(folder)
    loading = false
    if (result.status !== 'ok') { error = result.status === 'error' ? result.message : '请先登录 B 站'; return }
    original = result.value
    title = original.title; intro = original.intro; privacy = original.privacy
  }
  onMount(() => { void load() })
  function close(): void { if (!busy) onClose() }
  async function save(): Promise<void> {
    if (busy || !original || !changed || !title.trim()) return
    busy = true; error = ''
    const result = await editBiliFolder(folder, title.trim(), intro, privacy)
    busy = false
    if (!result.ok) { error = result.message; return }
    toast.success('已同步 B 站收藏夹资料')
    onSaved?.()
    onClose()
  }
</script>

<div class="library-modal-backdrop" use:playlistPortal role="presentation" onclick={event => { if (event.target === event.currentTarget) close() }}>
  <form class="library-modal" use:dialogFocus={close} use:desktopFeedback role="dialog" tabindex="-1" aria-modal="true" aria-label="编辑 B 站收藏夹" onsubmit={event => { event.preventDefault(); void save() }}>
    <h3 class="library-modal-title">编辑 B 站收藏夹</h3>
    {#if loading}<p role="status">正在读取收藏夹资料…</p>
    {:else if original}
      <label class="bili-edit-field">收藏夹名称<input class="library-modal-input" bind:value={title} maxlength={20} disabled={busy} /></label>
      <label class="bili-edit-field">简介<textarea class="library-modal-input" bind:value={intro} maxlength={200} rows={3} disabled={busy}></textarea></label>
      <label class="library-modal-check"><input type="checkbox" bind:checked={privacy} disabled={busy} /><span>私密收藏夹</span></label>
    {:else}
      <button type="button" class="library-modal-btn library-modal-btn-cancel" onclick={() => void load()}>重新读取</button>
    {/if}
    {#if error}<p class="library-modal-error" role="alert">{error}</p>{/if}
    <div class="library-modal-actions">
      <button type="button" class="library-modal-btn library-modal-btn-cancel" onclick={close} disabled={busy}>取消</button>
      <button type="submit" class="library-modal-btn library-modal-btn-confirm" disabled={busy || loading || !changed || !title.trim()}>{busy ? '保存中…' : '保存'}</button>
    </div>
  </form>
</div>

<style>
  .bili-edit-field { display: grid; gap: 6px; margin-bottom: 12px; font-size: 13px; color: var(--text-secondary); }
  textarea { resize: vertical; min-height: 72px; font: inherit; }
</style>
