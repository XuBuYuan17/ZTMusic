<script lang="ts">
  import PageState from './PageState.svelte'
  let { message = '加载失败', onRetry, compact = false, retrying = false }: {
    message?: string; onRetry?: () => void; compact?: boolean; retrying?: boolean
  } = $props()
</script>
<PageState class="error-block" kind="error" {message} {onRetry} {compact} {retrying} />
