<script lang="ts">
  import type { PageAction } from '../../app/page-chrome.svelte.ts'
  import BackButton from '../ui/BackButton.svelte'
  import PageHeading from '../ui/PageHeading.svelte'
  import IconActionButton from '../ui/IconActionButton.svelte'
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
