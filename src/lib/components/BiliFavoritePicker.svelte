<script lang="ts">
  import { onDestroy, onMount } from 'svelte'
  import { biliCover, biliFavoriteChanges, dealBiliVideo, loadBiliFolders, loadBiliMembership, type BiliMembership } from '../player/bilibili-library.ts'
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
  let failedCovers = $state(new Set<string>())
  let closeTimer: ReturnType<typeof setTimeout> | undefined
  const heading = $derived(fromFolder ? '移动到 B 站收藏夹' : '管理 B 站收藏')
  const targets = $derived(folders.filter(folder => folder.id !== fromFolder && !hiddenFolders.includes(folder.id)))
  const changes = $derived(fromFolder
    ? moveTo === null ? { add: [], del: [] } : biliFavoriteChanges(folders, selected, { from: fromFolder, to: moveTo })
    : biliFavoriteChanges(folders, selected))
  const changed = $derived(changes.add.length + changes.del.length > 0)
  const panelClass = $derived(`mobile-choice-sheet bili-picker${closing ? ' is-closing' : ''}`)
  const backdropClass = $derived(`mobile-choice-backdrop bili-picker-backdrop${closing ? ' is-closing' : ''}`)
  function coverInitial(title: string): string {
    return Array.from((title || '').trim())[0] || '♪'
  }
  function coverFailed(id: number): void {
    failedCovers = new Set(failedCovers).add(String(id))
  }
  async function load(): Promise<void> {
    loading = true; error = ''; folders = []; selected = new Set(); moveTo = null; failedCovers = new Set()
    hiddenFolders = hiddenBiliFolders()
    const [result, library] = await Promise.all([
      loadBiliMembership(bvid),
      loadBiliFolders().catch(() => null),
    ])
    loading = false
    if (result.status === 'ok') {
      const covers = new Map<string, string>()
      if (library?.status === 'ok') {
        for (const folder of library.value) {
          const cover = biliCover(folder.cover)
          if (cover) covers.set(String(folder.id), cover)
        }
      }
      folders = result.value.map(folder => ({
        ...folder,
        cover: biliCover(folder.cover) || covers.get(String(folder.id)) || '',
      }))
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
    const mobile = document.documentElement.classList.contains('mobile-runtime')
    const delay = reducedMotion() ? 0 : mobile ? 280 : 220
    closeTimer = setTimeout(() => { closeTimer = undefined; onClose() }, delay)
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

<MobileSheet title={heading} onClose={close} {panelClass} {backdropClass} motionDuration={380}>
  <div class="bili-picker-content">
    <header class="bili-picker-head">
      <div class="bili-picker-heading">
        <h2>{heading}</h2>
        {#if !loading && !error && targets.length}
          <span class="bili-picker-count">{targets.length} 个收藏夹</span>
        {/if}
      </div>
      <p title={title}>{title}</p>
    </header>
    {#if error}
      <p role="alert" class="bili-picker-error">{error}</p>
    {:else if loading}
      <div class="bili-picker-loading" role="status">
        <span class="bili-picker-loading__label">正在读取 B 站收藏夹…</span>
        {#each [0, 1, 2, 3] as i (i)}
          <div class="bili-picker-skeleton" aria-hidden="true" style={`--sk-delay:${i * 80}ms`}>
            <span class="bili-picker-skeleton__cover"></span>
            <span class="bili-picker-skeleton__copy"><i></i><i></i></span>
            <span class="bili-picker-skeleton__mark"></span>
          </div>
        {/each}
      </div>
    {:else if !targets.length}
      <div class="bili-picker-empty">
        <Icon name="music" size={26} strokeWidth={1.6} />
        <p>没有可用收藏夹</p>
        <span>可在音源设置中管理收藏夹显示</span>
      </div>
    {:else}
      <div class="bili-picker-list" role="group" aria-label="收藏夹">
        {#each targets as folder, index (folder.id)}
          {@const active = fromFolder ? moveTo === folder.id : selected.has(folder.id)}
          {@const cover = failedCovers.has(String(folder.id)) ? '' : biliCover(folder.cover)}
          <button class="bili-picker-row" type="button" disabled={applying || closing} aria-pressed={active}
            aria-label={`${folder.title}，${folder.count} 项${active ? '，已选中' : ''}`}
            style={`--row-delay:${Math.min(index, 8) * 16}ms`} onclick={() => toggle(folder.id)}>
            <span class="bili-picker-cover" class:is-fallback={!cover}>
              {#if cover}
                <img src={cover} alt="" loading="lazy" referrerpolicy="no-referrer" onerror={() => coverFailed(folder.id)} decoding="async" />
              {:else}
                <span class="bili-picker-cover__initial" aria-hidden="true">{coverInitial(folder.title)}</span>
              {/if}
            </span>
            <span class="bili-picker-copy">
              <strong>{folder.title}</strong>
              <small>{folder.count} 项{folder.selected ? ' · 已收藏' : ''}</small>
            </span>
            <span class="bili-picker-mark" class:selected={active}>
              <Icon name={active ? 'check' : 'add'} size={15} strokeWidth={2.2} />
            </span>
          </button>
        {/each}
      </div>
    {/if}
    <div class="bili-picker-actions">
      <button type="button" class="bili-picker-refresh" disabled={loading || applying || closing} onclick={() => void load()}>
        <Icon name="refresh" size={15} />刷新
      </button>
      <button type="button" class="bili-picker-save" disabled={loading || applying || closing || !changed} onclick={() => void apply()}>
        {applying ? '保存中…' : fromFolder ? '确认移动' : '保存收藏'}
      </button>
    </div>
  </div>
</MobileSheet>

<style>
  .bili-picker-content { display: flex; flex-direction: column; flex: 1; min-height: 0; max-height: min(72vh, 560px); overflow: hidden; }
  .bili-picker-head { flex: none; padding: 18px 20px 12px; min-width: 0; }
  .bili-picker-heading { display: flex; align-items: center; justify-content: space-between; gap: 10px; min-width: 0; }
  h2 { margin: 0; min-width: 0; color: var(--text); font-size: 18px; font-weight: 700; line-height: 1.3; }
  .bili-picker-count { flex: none; display: inline-flex; align-items: center; height: 22px; padding: 0 8px; border-radius: 999px; background: var(--bg-hover); color: var(--text-secondary); font-size: 11px; font-weight: 500; white-space: nowrap; }
  .bili-picker-head p { margin: 5px 0 0; color: var(--text-secondary); font-size: 12.5px; line-height: 1.5; display: -webkit-box; -webkit-line-clamp: 2; line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; overflow-wrap: anywhere; }
  .bili-picker-error { flex: none; margin: 0 16px 10px; padding: 10px 12px; border-radius: var(--radius-md); background: var(--danger-bg, rgba(255, 59, 48, .1)); color: var(--danger); font-size: 12.5px; line-height: 1.45; }
  .bili-picker-loading { position: relative; display: grid; gap: 3px; padding: 2px 10px 10px; }
  .bili-picker-loading__label { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); white-space: nowrap; }
  .bili-picker-skeleton { display: flex; align-items: center; gap: 12px; min-height: 64px; padding: 8px 10px 8px 8px; }
  .bili-picker-skeleton__cover { width: 48px; height: 48px; flex: none; border-radius: var(--radius-md); background: var(--bg-hover); animation: biliPickerPulse 1.2s ease-in-out infinite alternate; animation-delay: var(--sk-delay, 0ms); }
  .bili-picker-skeleton__copy { flex: 1; min-width: 0; display: grid; gap: 8px; }
  .bili-picker-skeleton__copy i { display: block; height: 10px; border-radius: 999px; background: var(--bg-hover); animation: biliPickerPulse 1.2s ease-in-out infinite alternate; animation-delay: var(--sk-delay, 0ms); }
  .bili-picker-skeleton__copy i:first-child { width: 46%; }
  .bili-picker-skeleton__copy i:last-child { width: 24%; height: 8px; }
  .bili-picker-skeleton__mark { width: 28px; height: 28px; flex: none; border-radius: 50%; background: var(--bg-hover); animation: biliPickerPulse 1.2s ease-in-out infinite alternate; animation-delay: var(--sk-delay, 0ms); }
  .bili-picker-empty { display: grid; justify-items: center; gap: 8px; padding: 34px 20px; color: var(--text-secondary); font-size: 12.5px; text-align: center; }
  .bili-picker-empty p { margin: 2px 0 0; color: var(--text); font-size: 14px; font-weight: 500; }
  .bili-picker-list { flex: 1; min-height: 0; display: grid; gap: 3px; align-content: start; padding: 2px 10px 10px; overflow-y: auto; overscroll-behavior: contain; }
  .bili-picker-row { display: flex; align-items: center; gap: 12px; width: 100%; min-height: 64px; padding: 8px 10px 8px 8px; border: 0; border-radius: var(--radius-md); background: transparent; color: var(--text); text-align: left; cursor: pointer; animation: biliPickerRowIn .26s cubic-bezier(.22, .82, .28, 1) backwards; animation-delay: var(--row-delay, 0ms); transition: background-color .16s ease, transform .18s ease; }
  .bili-picker-row:hover { background: var(--bg-hover); }
  .bili-picker-row:active:not(:disabled) { transform: scale(.985); }
  .bili-picker-row:disabled { opacity: .55; cursor: default; }
  .bili-picker-row[aria-pressed="true"] { background: var(--accent-bg); }
  .bili-picker-row[aria-pressed="true"]:hover { background: var(--accent-bg-hover, var(--accent-bg)); }
  .bili-picker-cover { position: relative; display: grid; place-items: center; flex: none; width: 48px; height: 48px; overflow: hidden; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-hover); color: var(--text-secondary); transition: border-color .16s ease, box-shadow .16s ease; }
  .bili-picker-cover.is-fallback { background: linear-gradient(145deg, var(--accent-bg), var(--bg-hover)); }
  .bili-picker-cover img { display: block; width: 100%; height: 100%; object-fit: cover; transition: transform .35s cubic-bezier(.22, .82, .28, 1); }
  .bili-picker-row:hover .bili-picker-cover img { transform: scale(1.04); }
  .bili-picker-cover__initial { font-size: 17px; font-weight: 700; line-height: 1; color: var(--accent); }
  .bili-picker-row[aria-pressed="true"] .bili-picker-cover { border-color: var(--accent); box-shadow: 0 0 0 1px var(--accent); }
  .bili-picker-copy { flex: 1; min-width: 0; display: grid; gap: 3px; }
  .bili-picker-copy strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 14px; line-height: 1.35; font-weight: 500; }
  .bili-picker-copy small { color: var(--text-secondary); font-size: 12px; line-height: 1.3; font-variant-numeric: tabular-nums; }
  .bili-picker-mark { display: grid; place-items: center; flex: none; width: 28px; height: 28px; border: 1px solid var(--border); border-radius: 50%; background: transparent; color: var(--text-tertiary); transition: background-color .16s ease, border-color .16s ease, color .16s ease, transform .22s cubic-bezier(.34, 1.56, .64, 1); }
  .bili-picker-row:hover .bili-picker-mark { border-color: var(--border-strong); color: var(--text-secondary); }
  .bili-picker-mark.selected { border-color: var(--accent); background: var(--accent); color: #fff; transform: scale(1.04); }
  .bili-picker-actions { display: flex; flex: none; align-items: center; justify-content: flex-end; gap: 8px; padding: 12px 16px calc(14px + env(safe-area-inset-bottom)); border-top: 1px solid var(--border); background: transparent; }
  .bili-picker-actions button { display: inline-flex; align-items: center; justify-content: center; gap: 6px; min-height: 38px; padding: 0 18px; border: 0; border-radius: 999px; font: inherit; font-size: 13px; font-weight: 500; cursor: pointer; transition: background-color .16s ease, transform .18s var(--ease-out), opacity .16s ease; }
  .bili-picker-actions button:active:not(:disabled) { transform: scale(.96); }
  .bili-picker-actions button:disabled { opacity: .42; cursor: default; }
  .bili-picker-actions button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .bili-picker-refresh { background: transparent; color: var(--text-secondary); }
  .bili-picker-refresh:hover:not(:disabled) { background: var(--bg-hover); color: var(--text); }
  .bili-picker-save { background: var(--accent); color: #fff; font-weight: 500; box-shadow: 0 4px 12px rgba(0, 0, 0, .14); }
  .bili-picker-save:hover:not(:disabled) { background: var(--accent-hover); }
  @keyframes biliPickerRowIn { from { opacity: 0; transform: translateY(6px); } to { opacity: 1; transform: translateY(0); } }
  @keyframes biliPickerPulse { from { opacity: .42; } to { opacity: 1; } }
  @media (prefers-reduced-motion: reduce) {
    .bili-picker-row, .bili-picker-cover, .bili-picker-mark, .bili-picker-cover img, .bili-picker-actions button { transition: none; animation: none; }
    .bili-picker-row:active:not(:disabled), .bili-picker-actions button:active:not(:disabled), .bili-picker-row:hover .bili-picker-cover img { transform: none; }
    .bili-picker-skeleton__cover, .bili-picker-skeleton__copy i, .bili-picker-skeleton__mark { animation: none; }
  }
</style>
