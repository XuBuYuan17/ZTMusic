<script lang="ts">
  import { dialogFocus, desktopPanel } from '../app/desktop-motion.ts'
  let { show = false, title = '确认', message = '', confirmText = '确定', cancelText = '取消', onConfirm, onCancel, danger = false }: {
    show?: boolean
    title?: string
    message?: string
    confirmText?: string
    cancelText?: string
    onConfirm?: () => void
    onCancel?: () => void
    danger?: boolean
  } = $props()

  function handleConfirm(): void {
    onConfirm?.()
  }
  function handleCancel(): void {
    onCancel?.()
  }

  function focusOnMount(node: HTMLElement): void {
    queueMicrotask(() => node.focus())
  }

  function handleOverlayClick(event: MouseEvent): void {
    if (event.target === event.currentTarget) handleCancel()
  }
</script>

<!-- 桌面 Escape 由 dialogFocus 按弹层栈处理；移动保留窗口级关闭 -->
<svelte:window onkeydown={(event) => { if (show && document.documentElement.classList.contains('mobile-runtime') && event.key === 'Escape') handleCancel() }} />

{#if show}
  <div class="confirm-overlay" role="presentation" onclick={handleOverlayClick}>
    <div class="confirm-card" transition:desktopPanel use:dialogFocus={handleCancel} role="dialog" tabindex="-1" aria-modal="true" aria-labelledby="confirm-title" aria-describedby="confirm-message">
      <div class="confirm-title" id="confirm-title">{title}</div>
      <p class="confirm-message" id="confirm-message">{message}</p>
      <div class="confirm-actions">
        <button class="confirm-btn confirm-btn-cancel" onclick={handleCancel} aria-label={cancelText} use:focusOnMount>{cancelText}</button>
        <button class="confirm-btn confirm-btn-confirm" class:danger onclick={handleConfirm} aria-label={confirmText}>{confirmText}</button>
      </div>
    </div>
  </div>
{/if}

<style>
  .confirm-overlay {
    position: fixed;
    inset: 0;
    z-index: var(--z-dialog);
    display: flex;
    align-items: center;
    justify-content: center;
    background: rgba(0,0,0,0.45);
  }
  .confirm-card {
    background: var(--bg-elevated);
    border: 1px solid var(--border);
    border-radius: var(--radius-xl);
    padding: 28px 32px;
    max-width: 360px;
    width: 90%;
    box-shadow: var(--shadow-lg);
    animation: scaleIn var(--dur-base) var(--ease-emphasized);
  }
  .confirm-title {
    font-size: 17px;
    font-weight: 700;
    color: var(--text);
    margin-bottom: 8px;
  }
  .confirm-message {
    font-size: 14px;
    color: var(--text-secondary);
    line-height: 1.5;
    margin: 0 0 24px;
  }
  .confirm-actions {
    display: flex;
    gap: 10px;
    justify-content: flex-end;
  }
  .confirm-btn {
    padding: 8px 20px;
    border-radius: var(--radius-sm);
    font-size: 14px;
    font-weight: 500;
    border: none;
    cursor: pointer;
    transition: background var(--dur-fast), transform var(--dur-fast);
  }
  .confirm-btn:active {
    transform: scale(0.96);
  }
  .confirm-btn:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .confirm-btn-cancel {
    background: var(--bg-hover);
    color: var(--text-secondary);
  }
  .confirm-btn-cancel:hover {
    background: var(--border);
  }
  .confirm-btn-confirm {
    background: var(--accent);
    color: #fff;
  }
  .confirm-btn-confirm:hover {
    background: var(--accent-hover);
  }
  .confirm-btn-confirm.danger {
    background: var(--danger);
  }
  .confirm-btn-confirm.danger:hover {
    background: var(--danger-hover);
  }
</style>
