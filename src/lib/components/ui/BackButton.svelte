<script lang="ts">
  import Icon from './Icon.svelte'

  /** 页面级返回：移动端页面条、封面页悬浮、PC 顶栏共用这一个，位置一律在右侧 */
  let { onclick, label = '返回上一页', tone = 'surface', variant = 'icon', icon = 'arrow-left' }: {
    onclick: () => void
    label?: string
    tone?: 'surface' | 'overlay'
    variant?: 'icon' | 'capsule'
    icon?: string
  } = $props()
</script>

{#if variant === 'capsule'}
  <button type="button" class="ly-back-capsule" aria-label={label} {onclick}>
    <span class="ly-back-icon"><Icon name={icon} size={20} strokeWidth={2} /></span>
    <span class="ly-back-label">{label}</span>
  </button>
{:else}
  <button type="button" class="back-button" class:back-button--overlay={tone === 'overlay'} aria-label={label} {onclick}>
    <Icon name="arrow-left" size={22} strokeWidth={2} />
  </button>
{/if}

<style>
  .back-button {
    flex: none;
    display: grid;
    place-items: center;
    width: var(--control-back);
    height: var(--control-back);
    padding: 0;
    border: 1px solid var(--border);
    border-radius: 50%;
    background: color-mix(in srgb, var(--bg-surface) 82%, transparent);
    backdrop-filter: blur(20px) saturate(160%);
    -webkit-backdrop-filter: blur(20px) saturate(160%);
    color: var(--text);
    cursor: pointer;
    transition: background-color var(--motion-feedback) ease, color var(--motion-feedback) ease, border-color var(--motion-feedback) ease, scale var(--motion-press) var(--ease-out);
  }

  .back-button:hover { border-color: color-mix(in srgb, var(--text) 22%, var(--border)); color: var(--text); }
  @media (prefers-reduced-motion: no-preference) { .back-button:active { scale: var(--motion-press-scale); } }
  @media (prefers-reduced-motion: reduce) { .back-button { transition: none; } }

  .back-button--overlay {
    border-color: rgb(255 255 255 / .18);
    background: rgb(0 0 0 / .35);
    color: #fff;
  }
</style>
