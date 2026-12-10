<script lang="ts">
  import { mobileDrag } from '../../app/mobile-interaction.ts'
  let { label = '关闭面板', onClose }: { label?: string; onClose: () => void } = $props()
  // Stable callback reads the current prop, including after a panel changes.
  const close = () => onClose()
</script>
<button class="m-sheet-handle" type="button" aria-label={label} onclick={close}
  use:mobileDrag={{ close, panel: true }}></button>
