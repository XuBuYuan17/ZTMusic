<script lang="ts">
  import type { Snippet } from 'svelte';
  import { mobileDrag } from '../app/mobile-interaction.ts';
  import { dialogFocus, desktopPanel, reducedMotion } from '../app/desktop-motion.ts';
  import { lyricMenu } from '../app/lyric-menu.ts';
  import Icon from './ui/Icon.svelte';
  import { fade } from 'svelte/transition';
  import { responsive } from '../utils/responsive.ts';

  interface MoreMenuItem {
    label: string;
    icon: string;
    action?: () => void;
    disabled?: boolean;
    keepOpen?: boolean;
    checked?: boolean;
    group?: string;
  }

  let {
    open = false,
    onToggle,
    onClose,
    items,
    message = '',
    cover = '',
    title = '',
    artist = '',
    desktopAnchor = null,
    menuWidth = 240,
    menuElement = $bindable(null),
    onDismiss,
    showItems = true,
    sourceDetail = false,
    children,
    nested,
  }: {
    open?: boolean
    onToggle?: () => void
    onClose?: () => void
    items: MoreMenuItem[]
    message?: string
    cover?: string
    title?: string
    artist?: string
    desktopAnchor?: HTMLElement | null
    menuWidth?: number
    menuElement?: HTMLDivElement | null
    onDismiss?: () => void
    showItems?: boolean
    sourceDetail?: boolean
    children?: Snippet
    nested?: Snippet
  } = $props();

  const groups = $derived.by(() => {
    const result: { label: string; items: MoreMenuItem[] }[] = [];
    for (const item of items) {
      if (!result.length || item.group) result.push({ label: item.group || '', items: [] });
      result[result.length - 1]!.items.push(item);
    }
    return result;
  });

  function handleItem(item: MoreMenuItem): void {
    if (!item.keepOpen) onClose?.();
    item.action?.();
  }

  function desktopPosition(node: HTMLElement, options: { anchor: HTMLElement | null; width: number; close: () => void }) {
    if (!options.anchor) return { update() {}, destroy() {} };
    const menu = lyricMenu(node, { anchor: options.anchor, width: options.width, close: options.close });
    return {
      update(next: typeof options) {
        if (next.anchor) menu.update({ anchor: next.anchor, width: next.width, close: next.close });
      },
      destroy() {
        menu.destroy();
        node.remove();
      },
    };
  }
</script>

<div class="am-more-shell" class:desktop-lyrics={!!desktopAnchor}>
  {#if !desktopAnchor}
  <button class="am-more-btn" class:active={open} type="button" aria-label="更多操作" aria-expanded={open} onclick={() => onToggle?.()}>
    <span class="am-more-dots" aria-hidden="true"><Icon name="more" size={24} /></span>
  </button>
  {/if}
  {#if open}
    {#if !desktopAnchor}
    <div class="am-more-backdrop" transition:fade={{ duration: document.documentElement.classList.contains('mobile-runtime') && !reducedMotion() ? 240 : 0 }} role="presentation" onclick={() => onClose?.()}></div>
    {/if}
    <div id={desktopAnchor ? 'pc-lyric-menu' : undefined} class="am-more-menu" class:desktop-lyrics={!!desktopAnchor} class:source-detail={!!desktopAnchor && sourceDetail} data-bottom-panel in:desktopPanel out:desktopPanel use:desktopPosition={{ anchor: desktopAnchor, width: menuWidth, close: () => onClose?.() }} use:dialogFocus={() => (onDismiss ?? onClose)?.()} bind:this={menuElement} tabindex="-1" role={$responsive.isMobile ? 'dialog' : 'menu'} aria-modal={$responsive.isMobile ? true : undefined} aria-label="更多操作菜单">
    {#if !desktopAnchor}
    <button class="m-sheet-handle" aria-label="关闭面板" onclick={() => onClose?.()} use:mobileDrag={{ close: () => onClose?.(), panel: true }}></button>
    {/if}
      <header class="am-more-track">
        {#if cover}<img src={cover} alt="" referrerpolicy="no-referrer" />{/if}
        <span><strong>{title}</strong><small>{artist}</small></span>
      </header>
      <div class="am-more-body">
      {#if showItems}{#each groups as group}
        <div class="am-more-group" role={group.label ? 'group' : undefined} aria-label={group.label || undefined}>
        {#each group.items as item}
        <button class="am-more-item" type="button" role={$responsive.isMobile ? undefined : item.checked === undefined ? 'menuitem' : 'menuitemcheckbox'} aria-label={item.label} aria-checked={$responsive.isMobile ? undefined : item.checked} aria-pressed={$responsive.isMobile ? item.checked : undefined} onclick={() => handleItem(item)} disabled={item.disabled}>
          <Icon name={item.icon} size={18} strokeWidth={1.8} />
          <span>{item.label}</span>
          {#if item.checked}<Icon name="check" size={16} class="am-more-check" aria-hidden="true" />{/if}
        </button>
        {/each}
        </div>
      {/each}{/if}
      {@render children?.()}
      {#if message}
        <div class="am-more-message" aria-live="polite">{message}</div>
      {/if}
      </div>
      {@render nested?.()}
    </div>
  {/if}
</div>

<style>
  .am-more-item :global(.am-more-check) { margin-inline-start: auto; }
  .am-more-body { display: contents; }
  .am-more-shell {
    position: absolute;
    top: calc(36px + env(safe-area-inset-top));
    right: 14px;
    z-index: 40;
  }
  .am-more-shell.desktop-lyrics { position: static; }
  .am-more-menu.desktop-lyrics { right: auto; bottom: auto; border: 1px solid var(--border); border-radius: var(--radius-lg); max-height: min(82dvh, 620px); padding: 10px 0; }

  .am-more-menu.desktop-lyrics.source-detail {
    background: var(--bg-surface);
    padding: 0;
    overflow: hidden;
  }
  .source-detail .am-more-track {
    flex: none;
    min-height: 82px;
    margin: 0;
    padding: 16px 22px;
    grid-template-columns: 52px minmax(0, 1fr);
    background: linear-gradient(110deg, color-mix(in srgb, var(--accent) 7%, var(--bg-surface)), var(--bg-elevated));
  }
  .source-detail .am-more-track img { width: 52px; height: 52px; }

  .am-more-btn {
    position: relative;
    z-index: 42;
    width: 38px;
    height: 38px;
    display: flex;
    align-items: center;
    justify-content: center;
    border-radius: var(--radius-sm);
    opacity: 0.9;
    color: rgba(255,255,255,0.92);
    background: rgba(20,20,20,0.28);
    box-shadow: inset 0 1px 0 rgba(255,255,255,0.08);
    backdrop-filter: blur(16px) saturate(140%);
    -webkit-backdrop-filter: blur(16px) saturate(140%);
    transition: transform 0.16s var(--ease-out), background 0.16s var(--ease-out), color 0.16s var(--ease-out), opacity 0.16s var(--ease-out);
  }

  .am-more-btn:hover,
  .am-more-btn:focus-visible {
    opacity: 0.88;
    background: rgba(255,255,255,0.1);
  }

  .am-more-btn:active {
    transform: scale(0.94);
  }

  .am-more-btn.active {
    opacity: 1;
    color: #fff;
    background: rgba(255,255,255,0.16);
    box-shadow: inset 0 1px 0 rgba(255,255,255,0.16), 0 8px 24px rgba(0,0,0,0.18);
  }

  .am-more-dots {
    display: grid;
    place-items: center;
  }
  :global(html.mobile-runtime) .am-more-dots { rotate: 90deg; }

  .am-more-backdrop {
    position: fixed;
    inset: 0;
    z-index: 41;
    background: transparent;
  }

  .am-more-menu {
    position: fixed;
    left: 0;
    right: 0;
    bottom: 0;
    z-index: 43;
    width: 100%;
    padding: 10px 0 calc(12px + env(safe-area-inset-bottom));
    display: flex;
    flex-direction: column;
    border: 1px solid var(--border);
    border-bottom: none;
    border-radius: var(--radius-md) var(--radius-md) 0 0;
    background: var(--bg-surface);
    box-shadow: 0 -8px 30px rgba(0,0,0,0.18);
    backdrop-filter: blur(40px) saturate(180%);
    -webkit-backdrop-filter: blur(40px) saturate(180%);
    max-height: min(82dvh, 620px);
    overflow-x: hidden;
    overflow-y: auto;
    animation: queue-slide-up 0.32s var(--ease-out);
  }

  .am-more-track {
    min-height: 70px;
    display: grid;
    grid-template-columns: 48px minmax(0, 1fr);
    align-items: center;
    gap: 12px;
    margin: 0 16px 8px;
    padding: 0 4px 10px;
    border-bottom: 1px solid var(--border);
  }

  .am-more-track img { width: 48px; height: 48px; border-radius: var(--radius-xs); object-fit: cover; }
  .am-more-track span { min-width: 0; display: grid; gap: 2px; }
  .am-more-track strong,
  .am-more-track small { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
  .am-more-track strong { font-size: 15px; font-weight: 700; }
  .am-more-track small { color: var(--text-secondary); font-size: 12px; }

  .am-more-group { display: contents; }

  .am-more-item {
    min-height: 44px;
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 20px;
    color: inherit;
    font-size: 14px;
    font-weight: 500;
    text-align: left;
    background: transparent;
    transition: background 0.1s;
  }

  .am-more-item :global(svg) {
    flex: 0 0 20px;
    color: var(--text-secondary);
  }

  .am-more-item span {
    min-width: 0;
    overflow: hidden;
    white-space: nowrap;
    text-overflow: ellipsis;
  }

  .am-more-item:hover {
    background: var(--bg-hover);
  }

  .am-more-item:active {
    background: var(--accent-bg);
  }

  .am-more-item:disabled {
    opacity: 0.38;
    transform: none;
  }

  .am-more-message {
    min-height: 24px;
    padding: 2px 20px 0;
    color: var(--text-secondary);
    font-size: 12px;
    font-weight: 700;
  }

  @keyframes queue-slide-up {
    from { opacity: 0; transform: translateY(24px); }
    to { opacity: 1; transform: translateY(0); }
  }
</style>
