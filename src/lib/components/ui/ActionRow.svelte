<script lang="ts">
  import type { Snippet } from 'svelte'
  import Icon from './Icon.svelte'
  let { label, icon, onclick, disabled = false, danger = false, checked,
    menu = false, class: className = '', iconSize = 18, strokeWidth = 1.8, leading, children, iconWrapperClass = '', dataPlaylistAction }: {
    label: string; icon: string; onclick: () => void; disabled?: boolean; danger?: boolean;
    checked?: boolean; menu?: boolean; class?: string; iconSize?: number; strokeWidth?: number; leading?: Snippet; children?: Snippet; iconWrapperClass?: string; dataPlaylistAction?: 'add' | 'remove'
  } = $props()
</script>

<button class={`zt-action-row ${className}`} class:danger class:menu={menu} type="button" {disabled} {onclick}
  role={menu ? (checked === undefined ? 'menuitem' : 'menuitemcheckbox') : undefined}
  aria-label={label} aria-checked={menu ? checked : undefined} aria-pressed={!menu ? checked : undefined} data-playlist-action={dataPlaylistAction}>
  {#if leading}{@render leading()}{:else if iconWrapperClass}<span class={iconWrapperClass}><Icon name={icon} size={iconSize} {strokeWidth} /></span>{:else}<Icon name={icon} size={iconSize} {strokeWidth} />{/if}
  <span>{label}</span>
  {@render children?.()}
  {#if checked}<Icon name="check" size={16} class="am-more-check" aria-hidden="true" />{/if}
</button>

<style>
  .zt-action-row { display:flex; align-items:center; min-width:0; min-height:var(--control-touch); gap:var(--space-3);
    padding:10px var(--space-5); border:0; background:transparent; color:var(--text); font:inherit; font-size:14px; font-weight:500; text-align:left; }
  .zt-action-row > :global(svg) { flex:none; color:var(--text-secondary); }
  /* Desktop menus share one compact row geometry; mobile keeps touch-sized rows. */
  .zt-action-row.menu {
    display:grid;
    grid-template-columns:24px minmax(0,1fr) auto;
    align-items:center;
    width:100%;
    min-height:var(--control-menu-desktop);
    gap:9px;
    padding:0 var(--space-2);
    border-radius:var(--radius-xs);
    font-size:13px;
  }
  .zt-action-row.menu > span:first-child {
    display:grid;
    place-items:center;
    overflow:visible;
  }
  .zt-action-row.menu > span:first-child > :global(svg) { color:var(--text-secondary); }
  .zt-action-row span { min-width:0; overflow:hidden; white-space:nowrap; text-overflow:ellipsis; }
  .zt-action-row :global(.am-more-check) { margin-inline-start:auto; }
  .zt-action-row.danger, .zt-action-row.danger > :global(svg) { color:var(--danger); }
  .zt-action-row:not(:disabled):hover { background:var(--bg-hover); }
  .zt-action-row:not(:disabled):active { background:var(--accent-bg); }
  .zt-action-row:disabled { opacity:.38; cursor:default; }
  .zt-action-row:focus-visible { outline:2px solid var(--accent); outline-offset:-2px; }
  @media(prefers-reduced-motion:no-preference) { .zt-action-row { transition:background var(--motion-feedback); } }
</style>
