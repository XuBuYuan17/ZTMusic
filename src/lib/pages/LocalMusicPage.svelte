<script lang="ts">
  import { onMount } from 'svelte'
  import { player } from '../stores/player.svelte.ts'
  import { router } from '../stores/router.svelte.ts'
  import { localMusic, type LocalTrack } from '../stores/local-music.svelte.ts'
  import Icon from '../components/ui/Icon.svelte'
  import ConfirmDialog from '../components/ConfirmDialog.svelte'
  import MobileSheet from '../components/ui/MobileSheet.svelte'
  import LocalTrackRow from '../components/local-music/LocalTrackRow.svelte'
  import WebDavPanel from '../components/local-music/WebDavPanel.svelte'
  import { getPageChromeHost } from '../app/page-chrome.svelte.ts'
  import { collectDroppedFiles, selectLocalTracks, type LocalSort, type LocalSourceFilter } from '../local-music/track-list.ts'

  let { mobile = false, active = true }: { mobile?: boolean; active?: boolean } = $props()

  const sourceFilters = [{ id: 'all', label: '全部' }, { id: 'local', label: '本机' }, { id: 'webdav', label: 'WebDAV' }] as const
  const sortOptions = [{ id: 'recent', label: '最近添加' }, { id: 'name', label: '按歌名' }, { id: 'artist', label: '按歌手' }] as const

  let sourceFilter = $state<LocalSourceFilter>('all')
  let sortBy = $state<LocalSort>('recent')
  let query = $state('')
  let sheet = $state<'import' | 'webdav' | 'track'>('import')
  let sheetOpen = $state(false)
  let webdavMode = $state<'connect' | 'manage' | 'edit'>('connect')
  let selectedTrack = $state<LocalTrack | null>(null)
  let importMenuOpen = $state(false)
  let sortMenuOpen = $state(false)
  let webdavMenuOpen = $state(false)
  let importWrap = $state<HTMLElement | null>(null)
  let sortWrap = $state<HTMLElement | null>(null)
  let webdavWrap = $state<HTMLElement | null>(null)
  let dragging = $state(false)
  let dragDepth = 0

  let fileInput = $state<HTMLInputElement | null>(null)
  let folderInput = $state<HTMLInputElement | null>(null)
  let deleteTarget = $state<LocalTrack | null>(null)
  let showClearConfirm = $state(false)

  const pageChrome = getPageChromeHost()
  const sourceCounts = $derived({ all: localMusic.tracks.length, local: localMusic.localTracks.length, webdav: localMusic.webdavTracks.length })
  const sourceIndex = $derived(Math.max(0, sourceFilters.findIndex((item) => item.id === sourceFilter)))
  const sortLabel = $derived(sortOptions.find((item) => item.id === sortBy)?.label || '排序')
  const filteredTracks = $derived(selectLocalTracks(localMusic.tracks, sourceFilter, query, sortBy))
  const sheetTitle = $derived(
    sheet === 'import' ? '导入音乐'
      : sheet === 'webdav' ? (localMusic.webdavConnected ? (webdavMode === 'edit' ? '编辑连接' : 'WebDAV 曲库') : '连接 WebDAV')
        : selectedTrack?.name || '歌曲操作',
  )

  function openSheet(kind: typeof sheet): void {
    importMenuOpen = false
    sortMenuOpen = false
    webdavMenuOpen = false
    sheet = kind
    sheetOpen = true
  }
  function closeSheet(): void { sheetOpen = false }
  function openWebdav(mode: 'connect' | 'manage' | 'edit'): void {
    webdavMode = mode
    openSheet('webdav')
  }
  function triggerInput(kind: 'file' | 'folder'): void {
    importMenuOpen = false
    closeSheet()
    if (kind === 'folder') folderInput?.click()
    else fileInput?.click()
  }
  function chooseImport(input: HTMLInputElement | null): void {
    closeSheet()
    input?.click()
  }
  function closeMenus(event: PointerEvent): void {
    if (!importMenuOpen && !sortMenuOpen && !webdavMenuOpen) return
    const target = event.target as Node | null
    if (importMenuOpen && importWrap && (!target || !importWrap.contains(target))) importMenuOpen = false
    if (sortMenuOpen && sortWrap && (!target || !sortWrap.contains(target))) sortMenuOpen = false
    if (webdavMenuOpen && webdavWrap && (!target || !webdavWrap.contains(target))) webdavMenuOpen = false
  }
  function closeMenusOnEscape(event: KeyboardEvent): void {
    if (event.key !== 'Escape') return
    importMenuOpen = false
    sortMenuOpen = false
    webdavMenuOpen = false
  }

  async function importSelection(event: Event & { currentTarget: HTMLInputElement }): Promise<void> {
    const input = event.currentTarget
    await localMusic.importFiles(input.files)
    input.value = ''
  }
  function playTrack(track: LocalTrack): void {
    const index = filteredTracks.findIndex((item) => item.id === track.id)
    player.playQueue(filteredTracks, Math.max(index, 0))
  }
  function playAll(): void {
    if (filteredTracks.length) player.playQueue(filteredTracks, 0)
  }
  async function confirmDelete(): Promise<void> {
    if (!deleteTarget) return
    player.removeTracksById([deleteTarget.id])
    await localMusic.remove(deleteTarget.id)
    deleteTarget = null
  }
  async function confirmClear(): Promise<void> {
    player.removeTracksById(localMusic.localTracks.map((track) => track.id))
    await localMusic.clear()
    showClearConfirm = false
  }

  function hasFiles(event: DragEvent): boolean {
    const types = event.dataTransfer?.types
    return !!types && Array.from(types).includes('Files')
  }
  function onDragEnter(event: DragEvent): void {
    if (mobile || !active || !hasFiles(event)) return
    event.preventDefault()
    dragDepth += 1
    dragging = true
  }
  function onDragOver(event: DragEvent): void {
    if (mobile || !active || !hasFiles(event)) return
    event.preventDefault()
    if (event.dataTransfer) event.dataTransfer.dropEffect = 'copy'
  }
  function onDragLeave(): void {
    if (!dragging) return
    dragDepth = Math.max(0, dragDepth - 1)
    if (!dragDepth) dragging = false
  }
  async function onDrop(event: DragEvent): Promise<void> {
    if (mobile || !active || !hasFiles(event)) return
    event.preventDefault()
    dragDepth = 0
    dragging = false
    if (!event.dataTransfer) return
    const files = await collectDroppedFiles(event.dataTransfer)
    if (files.length) await localMusic.importFiles(files)
  }

  onMount(() => { localMusic.init() })

  $effect(() => {
    if (!active) {
      closeSheet()
      importMenuOpen = false
      sortMenuOpen = false
      webdavMenuOpen = false
      dragging = false
      dragDepth = 0
    }
  })

  $effect(() => {
    if (!mobile || !active || !pageChrome) return
    return pageChrome.register(() => ({
      title: '本地音乐',
      back: () => { if (sheetOpen) closeSheet(); else router.goBack() },
      actions: [{ id: 'local-import', label: '导入', icon: 'add', placement: 'top' as const, disabled: localMusic.importing, run: () => openSheet('import') }],
    }))
  })
</script>

<svelte:window onpointerdown={closeMenus} onkeydown={closeMenusOnEscape}
  ondragenter={onDragEnter} ondragover={onDragOver} ondragleave={onDragLeave} ondrop={onDrop} />

{#snippet statusMessage()}
  {#if localMusic.error || localMusic.message}
    <div class="local-message" class:error={localMusic.error} role="status">{localMusic.error || localMusic.message}</div>
  {/if}
{/snippet}

{#snippet sourceSegmented()}
  <div class="local-seg" role="group" aria-label="歌曲来源" style:--seg-index={sourceIndex}>
    <span class="local-seg-thumb" aria-hidden="true"></span>
    {#each sourceFilters as filter (filter.id)}
      <button type="button" aria-pressed={sourceFilter === filter.id} onclick={() => { sourceFilter = filter.id }}>
        <span>{filter.label}</span><small>{sourceCounts[filter.id]}</small>
      </button>
    {/each}
  </div>
{/snippet}

{#snippet searchBox()}
  <label class="local-search">
    <Icon name="search" size={17} />
    <input type="search" bind:value={query} placeholder="搜索歌曲、歌手或文件名" aria-label="搜索本地音乐" />
  </label>
{/snippet}

{#snippet sortMenu()}
  <div class="local-menu-wrap" bind:this={sortWrap}>
    <button class="local-menu-btn" type="button" aria-haspopup="menu" aria-expanded={sortMenuOpen}
      onclick={() => { sortMenuOpen = !sortMenuOpen; importMenuOpen = false; webdavMenuOpen = false }}>
      <Icon name="list" size={16} /> {sortLabel}
    </button>
    {#if sortMenuOpen}
      <div class="local-menu" role="menu" aria-label="排序方式">
        {#each sortOptions as option (option.id)}
          <button type="button" role="menuitemradio" aria-checked={sortBy === option.id}
            onclick={() => { sortBy = option.id; sortMenuOpen = false }}>{option.label}</button>
        {/each}
      </div>
    {/if}
  </div>
{/snippet}

{#snippet desktopHeader()}
  <header class="local-header">
    <div class="local-heading">
      <h1>本地音乐{#if localMusic.tracks.length}<span class="local-count-badge">{localMusic.tracks.length}</span>{/if}</h1>
    </div>
    {#if localMusic.tracks.length}
      <div class="local-header-actions">
        {#if localMusic.webdavConnected}
          <div class="local-menu-wrap" bind:this={webdavWrap}>
            <button class="local-webdav-pill" type="button" aria-haspopup="menu" aria-expanded={webdavMenuOpen}
              onclick={() => { webdavMenuOpen = !webdavMenuOpen; importMenuOpen = false; sortMenuOpen = false }}>
              <i class="local-webdav-dot" aria-hidden="true"></i> WebDAV · 已连接
            </button>
            {#if webdavMenuOpen}
              <div class="local-menu" role="menu" aria-label="WebDAV 操作">
                <button type="button" role="menuitem" onclick={() => { webdavMenuOpen = false; void localMusic.connectWebDav() }}>
                  <Icon name="refresh" size={15} /> {localMusic.webdavLoading ? '扫描中…' : '重新扫描目录'}
                </button>
                <button type="button" role="menuitem" onclick={() => openWebdav('edit')}><Icon name="link" size={15} /> 编辑连接</button>
                <button type="button" role="menuitem" onclick={() => { webdavMenuOpen = false; localMusic.disconnectWebDav() }}><Icon name="close" size={15} /> 断开连接</button>
              </div>
            {/if}
          </div>
        {:else}
          <button class="local-webdav-pill local-webdav-pill--connect" type="button" onclick={() => openWebdav('connect')}>
            <Icon name="link" size={14} /> 连接 WebDAV
          </button>
        {/if}
        <button class="local-btn local-btn--primary" type="button" disabled={!filteredTracks.length || localMusic.importing || localMusic.scanning} onclick={playAll}>
          <Icon name="play" size={16} /> 播放全部
        </button>
        <div class="local-menu-wrap" bind:this={importWrap}>
          <button class="local-btn local-btn--secondary" type="button" aria-haspopup="menu" aria-expanded={importMenuOpen} disabled={localMusic.importing}
            onclick={() => { importMenuOpen = !importMenuOpen; sortMenuOpen = false; webdavMenuOpen = false }}>
            <Icon name="add" size={17} /> 导入
          </button>
          {#if importMenuOpen}
            <div class="local-menu local-import-menu" role="menu" aria-label="导入操作">
              <button type="button" role="menuitem" onclick={() => triggerInput('folder')}><Icon name="folder" size={16} /> 导入文件夹</button>
              <button type="button" role="menuitem" onclick={() => triggerInput('file')}><Icon name="add" size={16} /> 导入音频文件</button>
              <button type="button" role="menuitem" onclick={() => openWebdav(localMusic.webdavConnected ? 'edit' : 'connect')}><Icon name="link" size={16} /> {localMusic.webdavConnected ? '编辑 WebDAV' : '连接 WebDAV'}</button>
              {#if localMusic.localTracks.length}
                <span class="local-menu-sep" role="separator"></span>
                <button type="button" role="menuitem" class="danger" onclick={() => { importMenuOpen = false; showClearConfirm = true }}>清空本机导入</button>
              {/if}
            </div>
          {/if}
        </div>
      </div>
    {/if}
  </header>
{/snippet}

<div class="local-page fade-in" class:mobile>
  <input bind:this={fileInput} class="local-file-input" type="file" accept="audio/*,.mp3,.flac,.wav,.ogg,.opus,.m4a,.aac" multiple onchange={importSelection} />
  <input bind:this={folderInput} class="local-file-input" type="file" accept="audio/*,.mp3,.flac,.wav,.ogg,.opus,.m4a,.aac" multiple webkitdirectory={true} onchange={importSelection} />

  {#if !mobile}{@render desktopHeader()}{/if}

  {#if localMusic.importing}
    <div class="local-import-status" role="status">
      <span>正在导入 {localMusic.importCurrent} / {localMusic.importTotal}</span>
      <div><i style:width={localMusic.importTotal ? (localMusic.importCurrent / localMusic.importTotal * 100) + '%' : '0%'}></i></div>
    </div>
  {:else if !sheetOpen}
    {@render statusMessage()}
  {/if}

  {#if localMusic.tracks.length}
    {#if mobile}
      <div class="local-mobile-filters">
        {@render sourceSegmented()}
        {#if localMusic.webdavConnected}
          <button class="local-webdav-pill" type="button" aria-haspopup="dialog" onclick={() => openWebdav('manage')}>
            <i class="local-webdav-dot" aria-hidden="true"></i> WebDAV · 已连接
          </button>
        {:else}
          <button class="local-webdav-pill local-webdav-pill--connect" type="button" aria-haspopup="dialog" onclick={() => openWebdav('connect')}>
            <Icon name="link" size={14} /> 连接 WebDAV
          </button>
        {/if}
      </div>
    {/if}
    <div class="local-toolbar">
      <div class="local-toolbar-left">
        {#if !mobile}{@render sourceSegmented()}{/if}
        {@render searchBox()}
      </div>
      <div class="local-toolbar-right">
        {@render sortMenu()}
        <button class="local-icon-btn" type="button" aria-label="重新扫描曲库" title="重新扫描" disabled={localMusic.scanning || localMusic.webdavLoading}
          onclick={() => localMusic.rescan()}>
          <span class:spinning={localMusic.scanning || localMusic.webdavLoading}><Icon name="refresh" size={17} /></span>
        </button>
      </div>
    </div>
  {/if}

  {#if localMusic.loading || !localMusic.initialized}
    <div class="local-empty" role="status">正在读取本地曲库…</div>
  {:else if !localMusic.tracks.length}
    <div class="local-empty">
      <span class="local-empty-icon"><Icon name="folder" size={30} /></span>
      <h2>还没有本地歌曲</h2>
      <p>导入音频文件或整个文件夹，把它们收进同一个曲库，随时播放。</p>
      <div class="local-empty-actions">
        <button class="local-btn local-btn--primary" type="button" disabled={localMusic.importing} onclick={() => folderInput?.click()}>
          <Icon name="folder" size={17} /> 导入文件夹
        </button>
        <button class="local-btn local-btn--secondary" type="button" disabled={localMusic.importing} onclick={() => fileInput?.click()}>
          <Icon name="add" size={17} /> 选择文件
        </button>
      </div>
      <button class="local-empty-webdav" type="button" onclick={() => openWebdav(localMusic.webdavConnected ? 'manage' : 'connect')}>或连接 WebDAV 远程曲库 ›</button>
      <small class="local-empty-hint">{mobile ? '支持 FLAC · WAV · MP3 · M4A 等常见格式' : '支持直接拖入 FLAC · WAV · MP3 · M4A'}</small>
    </div>
  {:else if !filteredTracks.length}
    <div class="local-empty local-empty--compact">
      {query.trim() ? `没有匹配“${query.trim()}”的本地歌曲` : sourceFilter === 'webdav' ? '还没有 WebDAV 歌曲' : '还没有本机歌曲'}
    </div>
  {:else}
    <div class="local-list" role="list">
      {#each filteredTracks as track, index (track.id)}
        <LocalTrackRow track={track} {index} {mobile} active={player.id === track.id} playing={player.id === track.id && player.playing}
          onPlay={() => playTrack(track)} onMenu={() => { selectedTrack = track; openSheet('track') }} onDelete={() => deleteTarget = track} />
      {/each}
    </div>
  {/if}

  {#if mobile && localMusic.localTracks.length}
    <button class="local-clear" type="button" onclick={() => showClearConfirm = true}>清空本机导入</button>
  {/if}

  {#if dragging}
    <div class="local-drop-overlay" role="status">
      <span class="local-drop-icon"><Icon name="folder" size={34} /></span>
      <strong>松开以导入到本地曲库</strong>
      <span>支持 FLAC · WAV · MP3 · M4A</span>
    </div>
  {/if}
</div>

{#if active && sheetOpen}
  <MobileSheet title={sheetTitle} panelClass="mobile-choice-sheet local-sheet" backdropClass="mobile-choice-backdrop local-sheet-backdrop"
    closeLabel={'关闭' + sheetTitle} onClose={closeSheet}>
    {#snippet header()}
      <header><h2>{sheetTitle}</h2><button class="mobile-choice-done local-sheet-done" type="button" onclick={closeSheet}>完成</button></header>
    {/snippet}
    <div class="mobile-choice-body">
      {#if sheet === 'import'}
        <button class="mobile-choice-option" type="button" onclick={() => triggerInput('folder')}><Icon name="folder" size={20} /><span>导入文件夹</span></button>
        <button class="mobile-choice-option" type="button" onclick={() => triggerInput('file')}><Icon name="add" size={20} /><span>导入音频文件</span></button>
        <button class="mobile-choice-option" type="button" onclick={() => openWebdav(localMusic.webdavConnected ? 'edit' : 'connect')}>
          <Icon name="link" size={20} /><span>{localMusic.webdavConnected ? '编辑 WebDAV' : '连接 WebDAV'}</span>
        </button>
        {#if localMusic.localTracks.length}
          <button class="mobile-choice-option local-remove-action" type="button" onclick={() => { closeSheet(); showClearConfirm = true }}>
            <Icon name="trash" size={20} /><span>清空本机导入</span>
          </button>
        {/if}
      {:else if sheet === 'webdav'}
        <WebDavPanel mode={webdavMode} onDone={closeSheet} />
      {:else if selectedTrack}
        <button class="mobile-choice-option local-remove-action" type="button" onclick={() => { deleteTarget = selectedTrack; closeSheet() }}>
          <Icon name="trash" size={19} /><span>从曲库移除</span>
        </button>
      {/if}
    </div>
  </MobileSheet>
{/if}

<ConfirmDialog
  show={Boolean(deleteTarget)}
  title={deleteTarget?.source === 'webdav' ? '移除 WebDAV 歌曲' : '移除本地歌曲'}
  message={deleteTarget?.source === 'webdav' ? `将从本次 WebDAV 列表中移除“${deleteTarget?.name || ''}”，不会删除远程文件。` : `将删除哲听保存的“${deleteTarget?.name || ''}”副本，不会删除原始文件。`}
  confirmText="移除"
  danger={true}
  onConfirm={confirmDelete}
  onCancel={() => deleteTarget = null}
/>

<ConfirmDialog
  show={showClearConfirm}
  title="清空本机导入"
  message={`将删除哲听保存的 ${localMusic.localTracks.length} 首歌曲副本，不会删除原始文件。WebDAV 列表会保留。`}
  confirmText="清空"
  danger={true}
  onConfirm={confirmClear}
  onCancel={() => showClearConfirm = false}
/>
