<script lang="ts">
  import { responsive } from '../utils/responsive.ts'
  import Icon from './ui/Icon.svelte'
  import MobileSheet from './ui/MobileSheet.svelte'

  let { label, description, fullRow = false, rowHint, value, options, onChange }: {
    label: string
    description?: string
    fullRow?: boolean
    rowHint?: string
    value: string
    options: { value: string; label: string; preview?: string }[]
    onChange: (value: string) => void
  } = $props()
  let open = $state(false)
  const selected = $derived(options.find(option => option.value === value))
  const selectedLabel = $derived(selected?.label || value)
  const close = () => { open = false }
  let wrapper = $state<HTMLElement | null>(null)
  let trigger = $state<HTMLButtonElement | null>(null)
  let pos = $state({ left: 0, top: 0, width: 168, up: false })

  function place(): void {
    const rect = trigger?.getBoundingClientRect()
    if (!rect) return
    const width = Math.max(168, Math.round(rect.width))
    const up = rect.bottom + 260 > window.innerHeight
    pos = {
      width,
      up,
      left: Math.max(8, Math.min(rect.right - width, window.innerWidth - width - 8)),
      top: up ? rect.top - 6 : rect.bottom + 6,
    }
  }

  function toggle(): void {
    if (open) { close(); return }
    place()
    open = true
  }

  // PC 下拉浮在弹层里（不会被设置卡片的圆角裁掉）：点外面或 Esc 关闭，滚动时跟着按钮走
  $effect(() => {
    if ($responsive.isMobile || !open) return
    function dismiss(event: Event): void {
      if (event instanceof KeyboardEvent) { if (event.key === 'Escape') open = false; return }
      if (event.target instanceof Node && wrapper?.contains(event.target)) return
      open = false
    }
    const follow = () => place()
    window.addEventListener('pointerdown', dismiss, true)
    window.addEventListener('keydown', dismiss)
    window.addEventListener('scroll', follow, true)
    window.addEventListener('resize', follow)
    return () => {
      window.removeEventListener('pointerdown', dismiss, true)
      window.removeEventListener('keydown', dismiss)
      window.removeEventListener('scroll', follow, true)
      window.removeEventListener('resize', follow)
    }
  })
</script>

{#snippet optionLabel(text: string, preview?: string)}
  {#if preview}
    <span class="setting-option-label">
      <span class="setting-option-swatch" style:background={preview} aria-hidden="true"></span>
      <span>{text}</span>
    </span>
  {:else}
    <span>{text}</span>
  {/if}
{/snippet}

{#if $responsive.isMobile}
  <button class="settings-select mobile-setting-select" class:mobile-setting-select--row={fullRow} type="button" aria-label={`${label}：${selectedLabel}`} aria-haspopup="dialog" aria-expanded={open} onclick={() => open = true}>
    {#if fullRow}
      <span class="setting-select-row-copy">
        <strong>{label}</strong>
        {#if rowHint}<small>{rowHint}</small>{/if}
      </span>
      <span class="setting-select-row-value">{@render optionLabel(selectedLabel, selected?.preview)}</span>
    {:else}
      {@render optionLabel(selectedLabel, selected?.preview)}
    {/if}
  </button>
{:else}
  <span class="setting-select-wrap" bind:this={wrapper}>
    <button bind:this={trigger} class="setting-trigger" class:on={open} type="button"
      aria-haspopup="listbox" aria-expanded={open} aria-label={`${label}：${selectedLabel}`} onclick={toggle}>
      {@render optionLabel(selectedLabel, selected?.preview)}
      <Icon name="chevron-down" size={14} />
    </button>
    {#if open}
      <div class="setting-popover" class:up={pos.up} role="listbox" aria-label={label}
        style:left={`${pos.left}px`} style:top={`${pos.top}px`} style:min-width={`${pos.width}px`}>
        {#each options as option (option.value)}
          <button type="button" role="option" class:active={value === option.value} aria-selected={value === option.value}
            onclick={() => { if (value !== option.value) onChange(option.value); close() }}>
            {@render optionLabel(option.label, option.preview)}
            {#if value === option.value}<Icon name="check" size={16} />{/if}
          </button>
        {/each}
      </div>
    {/if}
  </span>
{/if}

{#if open && $responsive.isMobile}
  <MobileSheet title={label} closeLabel={`关闭${label}`} onClose={close}>
    {#snippet header()}
      <header>
        <div class="setting-select-heading">
          <h2>{label}</h2>
          {#if description}<p>{description}</p>{/if}
        </div>
        <button class="mobile-choice-done" type="button" onclick={close}><span class="settings-button-label">完成</span></button>
      </header>
    {/snippet}
    <div class="mobile-choice-body" role="group" aria-label={label}>
      {#each options as option}
        <button class="mobile-choice-option" class:active={value === option.value} type="button" aria-pressed={value === option.value} onclick={() => { if (value !== option.value) onChange(option.value) }}>
          {@render optionLabel(option.label, option.preview)}{#if value === option.value}<Icon name="check" size={20} />{/if}
        </button>
      {/each}
    </div>
  </MobileSheet>
{/if}

<style>
  .setting-option-label { display: inline-flex; align-items: center; gap: 10px; min-width: 0; }
  .setting-option-swatch { flex: 0 0 20px; height: 20px; border-radius: 50%; border: 1px solid var(--border); }
  .mobile-setting-select.mobile-setting-select--row {
    display: flex; align-items: center; justify-content: space-between;
    width: 100%; max-width: none; min-height: 64px; padding: 10px 16px; gap: 12px;
    border: 0; border-radius: 0; background-color: transparent; color: var(--text); text-align: start;
  }
  .mobile-setting-select--row:focus-visible { outline: 2px solid var(--md-primary); outline-offset: -3px; }
  .setting-select-row-copy { flex: 1; min-width: 0; display: grid; gap: 4px; overflow-wrap: anywhere; }
  .setting-select-row-copy strong { font-size: 1.0625rem; line-height: 1.4; font-weight: 400; }
  .setting-select-row-copy small { color: var(--text-secondary); font-size: .8125rem; line-height: 1.5; }
  .setting-select-row-value { flex: 0 1 auto; max-width: 48%; min-width: 0; color: var(--text-secondary); font-size: .9375rem; text-align: end; }
  .setting-select-heading p { margin: 4px 0 0; color: var(--text-secondary); font-size: .8125rem; line-height: 1.4; }

  /* PC：值做成胶囊按钮，点开是贴住按钮的小下拉，不再用原生 select */
  .setting-select-wrap { position: relative; display: inline-flex; min-width: 0; }
  .setting-trigger {
    display: inline-flex; align-items: center; gap: 8px; min-height: 36px; max-width: 260px;
    padding: 0 10px 0 13px; border: 1px solid var(--border); border-radius: 999px;
    background: color-mix(in srgb, var(--text) 5%, transparent); color: var(--text);
    font: inherit; font-size: .9375rem; cursor: pointer; transition: background-color 140ms ease, border-color 140ms ease;
  }
  .setting-trigger:hover { background: color-mix(in srgb, var(--text) 9%, transparent); border-color: color-mix(in srgb, var(--text) 18%, var(--border)); }
  .setting-trigger.on { background: var(--md-primary-container); border-color: color-mix(in srgb, var(--md-primary) 45%, transparent); color: var(--md-primary); }
  .setting-trigger:focus-visible { outline: 2px solid var(--md-primary); outline-offset: 2px; }
  .setting-trigger :global(svg) { flex: 0 0 auto; opacity: .6; transition: transform 160ms ease; }
  .setting-trigger.on :global(svg) { transform: rotate(180deg); opacity: 1; }
  .setting-trigger :global(.setting-option-label) { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }

  .setting-popover {
    position: fixed; z-index: 60;
    display: grid; gap: 2px; max-width: 280px; padding: 6px;
    border: 1px solid var(--border); border-radius: var(--radius-md);
    background: var(--bg-elevated); box-shadow: var(--shadow-lg);
  }
  .setting-popover.up { transform: translateY(-100%); }
  .setting-popover button {
    display: flex; align-items: center; justify-content: space-between; gap: 10px;
    min-height: 34px; padding: 0 10px; border: 0; border-radius: var(--radius-sm);
    background: transparent; color: var(--text); font: inherit; font-size: .875rem;
    text-align: start; cursor: pointer;
  }
  .setting-popover button:hover { background: var(--bg-hover); }
  .setting-popover button.active { color: var(--md-primary); }
  .setting-popover button :global(svg) { flex: 0 0 auto; }
</style>
