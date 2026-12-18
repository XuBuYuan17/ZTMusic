<script lang="ts">
  import type { Snippet } from 'svelte'

  let { mobile = false, className = '', children }: {
    mobile?: boolean
    className?: string
    children: Snippet
  } = $props()
</script>

<div class={`editorial-page ${className}`.trim()} class:is-mobile={mobile}>
  {@render children()}
</div>

<style>
  .editorial-page {
    --editorial-gutter: 44px;
    width: calc(100% + var(--editorial-gutter) * 2);
    max-width: none;
    margin: -32px calc(-1 * var(--editorial-gutter)) 0;
    padding: 0 0 24px;
    min-width: 0;
    display: grid;
    gap: 18px;
    color: var(--text);
    box-sizing: border-box;
  }

  .editorial-page.is-mobile {
    width: auto;
    margin: -16px calc(-1 * max(var(--mobile-content-gutter), env(safe-area-inset-right))) 0 calc(-1 * max(var(--mobile-content-gutter), env(safe-area-inset-left)));
    padding-bottom: 12px;
    gap: 12px;
  }

  .editorial-page :global(.editorial-tracks) {
    min-width: 0;
    display: grid;
    gap: 14px;
    padding: 4px var(--editorial-gutter) 0;
  }

  .editorial-page.is-mobile :global(.editorial-tracks) {
    padding: 2px max(var(--mobile-content-gutter), env(safe-area-inset-left)) 0 max(var(--mobile-content-gutter), env(safe-area-inset-right));
  }

  @media (max-width: 900px) {
    .editorial-page:not(.is-mobile) { --editorial-gutter: 16px; }
  }

  @media (max-height: 560px) {
    .editorial-page:not(.is-mobile) { margin-top: -12px; }
  }
</style>
