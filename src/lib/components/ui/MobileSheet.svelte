<script lang="ts">
  /**
   * 移动端底部面板的统一外壳：portal + 遮罩 + dialog 语义 + 抓手 + 下拉关闭。
   *
   * 面板本身的样式仍然归各自的类（mobile-choice-sheet / sort-sheet / am-more-menu …），
   * 这里只收口那圈每个面板都抄一遍的样板，顺便让层级和关闭手势只有一个实现。
   */
  import { fade } from 'svelte/transition'
  import type { Snippet } from 'svelte'
  import { dialogFocus, reducedMotion } from '../../app/desktop-motion.ts'
  import { mobileDrag, mobileSheet } from '../../app/mobile-interaction.ts'

  let {
    show = true,
    title,
    closeLabel = `关闭${title}`,
    panelClass = 'mobile-choice-sheet',
    backdropClass = 'mobile-choice-backdrop',
    bottomPanel = true,
    desktopCentered = false,
    onClose,
    onDismiss,
    onOutroEnd,
    header,
    children,
  }: {
    show?: boolean
    title: string
    closeLabel?: string
    panelClass?: string
    backdropClass?: string
    bottomPanel?: boolean
    desktopCentered?: boolean
    onClose: () => void
    onDismiss?: () => void
    onOutroEnd?: (event: Event) => void
    header?: Snippet
    children?: Snippet
  } = $props()

  function portal(node: HTMLElement) {
    document.body.append(node)
    return { destroy() { node.remove() } }
  }
</script>

{#if show}
  <div class="sheet-host" use:portal>
    <button class={backdropClass} type="button" aria-label={closeLabel} onclick={onDismiss ?? onClose} transition:fade={{ duration: reducedMotion() ? 0 : 240 }}></button>
    <div class={panelClass} data-bottom-panel={bottomPanel ? '' : undefined} role="dialog" aria-modal="true" aria-label={title} tabindex="-1"
      use:dialogFocus={onClose} in:mobileSheet={{ desktopCentered }} out:mobileSheet={{ desktopCentered }} onoutroend={onOutroEnd}>
      <button class="m-sheet-handle" type="button" aria-label={closeLabel} onclick={onClose} use:mobileDrag={{ close: onClose, panel: true }}></button>
      {@render header?.()}
      {@render children?.()}
    </div>
  </div>
{/if}

<style>
  .sheet-host { display: contents; }
</style>
