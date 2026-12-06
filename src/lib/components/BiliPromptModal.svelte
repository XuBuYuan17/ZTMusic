<script lang="ts">
  import { dialogFocus, desktopFeedback } from '../app/desktop-motion.ts'

  // 通用单输入弹窗（样式复用 library-modal 全局类）：B 站新建收藏夹 / 添加视频
  let {
    title,
    placeholder = '',
    maxlength = 20,
    privacyLabel = '',
    confirmText = '确定',
    initiallyFocused = false,
    onClose,
    onSubmit,
  }: {
    title: string
    placeholder?: string
    maxlength?: number
    privacyLabel?: string
    confirmText?: string
    initiallyFocused?: boolean
    onClose?: () => void
    /** 抛错即视为失败，错误文案直接提示给用户 */
    onSubmit?: (value: string, privacy: boolean) => Promise<void>
  } = $props()

  let value = $state('')
  let privacy = $state(false)
  let busy = $state(false)
  let error = $state('')

  function focusOnMount(node: HTMLInputElement) {
    if (initiallyFocused) queueMicrotask(() => node.focus())
  }

  function close(): void {
    if (busy) return
    onClose?.()
  }

  function handleKeydown(event: KeyboardEvent): void {
    if (event.key === 'Escape' && document.documentElement.classList.contains('mobile-runtime')) {
      event.preventDefault()
      close()
    }
  }

  function handleBackdrop(event: MouseEvent): void {
    if (event.target === event.currentTarget) close()
  }

  async function submit(): Promise<void> {
    if (busy) return
    const text = value.trim()
    if (!text) return
    busy = true
    error = ''
    try {
      await onSubmit?.(text, privacy)
      onClose?.()
    } catch (e) {
      error = (e as { message?: string } | null)?.message || '操作失败'
    } finally {
      busy = false
    }
  }
</script>

<svelte:window onkeydown={handleKeydown} />

<div class="library-modal-backdrop" role="presentation" onclick={handleBackdrop}>
  <div class="library-modal" use:dialogFocus={close} use:desktopFeedback role="dialog" tabindex="-1" aria-modal="true" aria-label={title}>
    <h3 class="library-modal-title">{title}</h3>
    <input
      class="library-modal-input"
      type="text"
      {placeholder}
      bind:value
      {maxlength}
      use:focusOnMount
      onkeydown={(e) => { if (e.key === 'Enter') { e.preventDefault(); void submit() } }}
    />
    {#if privacyLabel}
      <label class="library-modal-check">
        <input type="checkbox" bind:checked={privacy} disabled={busy} />
        <span>{privacyLabel}</span>
      </label>
    {/if}
    {#if error}<p class="library-modal-error" role="alert">{error}</p>{/if}
    <div class="library-modal-actions">
      <button class="library-modal-btn library-modal-btn-cancel" type="button" onclick={close} disabled={busy}>取消</button>
      <button class="library-modal-btn library-modal-btn-confirm" type="button" onclick={submit} disabled={busy || !value.trim()}>{busy ? '处理中…' : confirmText}</button>
    </div>
  </div>
</div>
