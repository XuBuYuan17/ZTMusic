<script lang="ts">
  import { progressiveCover } from '../utils/image.ts';

  let { source, size = 600, class: className = '', hideOnError = true }: {
    source: string;
    size?: number;
    class?: string;
    hideOnError?: boolean;
  } = $props();
</script>

<!-- Layout belongs to the parent square slot, never the decoded bitmap. -->
<img class={className} draggable="false" alt="" referrerpolicy="no-referrer"
  use:progressiveCover={{ source, size }}
  onerror={(event) => { if (hideOnError) event.currentTarget.setAttribute('hidden', '') }}
  onload={(event) => event.currentTarget.removeAttribute('hidden')} decoding="async" />
