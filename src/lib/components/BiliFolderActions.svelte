<script lang="ts">
  import { createBiliFolder, dealBiliVideo, deleteBiliFolder, biliCover, type BiliFolder } from '../player/bilibili-library.ts'
  import { bilibiliInput } from '../player/bilibili-track.ts'
  import { router } from '../stores/router.svelte.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import BiliPromptModal from './BiliPromptModal.svelte'
  import BiliFolderEditor from './BiliFolderEditor.svelte'
  import ConfirmDialog from './ConfirmDialog.svelte'
  import PlaylistActionSheet, { playlistPortal, type PlaylistAction } from './PlaylistActionSheet.svelte'

  let { folder = null, onClose }: { folder?: BiliFolder | null; onClose: () => void } = $props()
  let panel = $state<'menu' | 'add' | 'edit' | 'delete'>('menu')
  let deleting = $state(false)
  const actions: PlaylistAction[] = [
    { label: '打开收藏夹', icon: 'folder', onSelect: () => { if (folder) void router.goBiliFolder(folder); onClose() } },
    { label: '添加视频', icon: 'add', onSelect: () => panel = 'add' },
    { label: '编辑收藏夹', icon: 'edit', onSelect: () => panel = 'edit' },
    { label: '删除收藏夹（同步 B 站）', icon: 'trash', danger: true, onSelect: () => panel = 'delete' },
  ]
  async function create(title: string, privacy: boolean): Promise<void> {
    const result = await createBiliFolder(title, privacy)
    if (!result.ok) throw new Error(result.message)
    toast.success('已在 B 站新建收藏夹')
  }
  async function add(text: string): Promise<void> {
    const parsed = bilibiliInput(text)
    if (!parsed || !folder) throw new Error('请输入有效的 BV 号或 B 站视频链接')
    const result = await dealBiliVideo(parsed.bvid, [folder.id])
    if (!result.ok) throw new Error(result.message)
    toast.success('已加入 B 站收藏夹')
  }
  async function remove(): Promise<void> {
    if (!folder || deleting) return
    deleting = true
    const result = await deleteBiliFolder(folder.id)
    deleting = false
    if (!result.ok) { toast.error(result.message); return }
    toast.success('已删除 B 站收藏夹')
    onClose()
  }
</script>

<div use:playlistPortal>
  {#if !folder}
    <BiliPromptModal title="新建 B 站收藏夹" placeholder="收藏夹名称" maxlength={20}
      privacyLabel="设为私密收藏夹" confirmText="创建" {onClose} onSubmit={create} />
  {:else if panel === 'menu'}
    <PlaylistActionSheet title={folder.title} cover={biliCover(folder.cover)} label="B 站收藏夹管理"
      {actions} {onClose} bottomOnDesktop />
  {:else if panel === 'edit'}
    <BiliFolderEditor folder={folder.id} {onClose} />
  {:else if panel === 'add'}
    <BiliPromptModal title={`添加视频到「${folder.title}」`} placeholder="BV 号或 B 站视频链接" maxlength={300}
      confirmText="加入收藏夹" {onClose} onSubmit={add} />
  {:else}
    <ConfirmDialog show title="删除 B 站收藏夹" message={`确定删除「${folder.title}」？此操作会同步到 B 站，不只是从哲听隐藏。`}
      confirmText={deleting ? '删除中…' : '删除'} danger onConfirm={() => void remove()} onCancel={() => { if (!deleting) onClose() }} />
  {/if}
</div>
