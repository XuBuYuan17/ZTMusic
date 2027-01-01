<script lang="ts">
  import type { PageAction } from '../../../../src/lib/app/page-chrome.svelte.ts'
  import BackButton from '../../../../src/lib/components/ui/BackButton.svelte'
  import PageHeading from '../../../../src/lib/components/ui/PageHeading.svelte'
  import IconActionButton from '../../../../src/lib/components/ui/IconActionButton.svelte'
  let { title, hiddenTitle = false, collapsed = false, actions: items, onBack }: {
    title: string; hiddenTitle?: boolean; collapsed?: boolean; actions: PageAction[]; onBack: () => void
  } = $props()
</script>
<PageHeading variant="shell" class={`mobile-page-bar ${collapsed ? 'collapsed' : ''}`}
  {title} titleClass={hiddenTitle ? 'mobile-playlist-label' : ''} actionsClass="mobile-detail-actions">
  {#snippet actions()}
    <BackButton onclick={onBack} />
    {#each items as action (action.id)}
      <IconActionButton icon={action.icon} label={action.label} disabled={action.disabled} onclick={action.run} size={24} />
    {/each}
  {/snippet}
</PageHeading>
