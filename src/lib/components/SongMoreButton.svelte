<script lang="ts">
  import MoreButton from './ui/MoreButton.svelte'

  let { class: className = '', songName, onOpen }: {
    class?: string
    songName: string
    onOpen: (event: MouseEvent) => void
  } = $props()
</script>

<MoreButton class={`song-more-button ${className}`} label={`更多操作：${songName}`} {onOpen} />
