<script lang="ts">
  import { queueEdits } from '../stores/queue-edits.svelte.ts'
</script>
{#if queueEdits.confirming}
  <div class="queue-edit-feedback">
    <span>确定清空播放队列？</span>
    <button type="button" onclick={queueEdits.cancelClear}>取消</button>
    <button type="button" class="danger" onclick={queueEdits.confirmClear}>确认清空</button>
  </div>
{:else if queueEdits.canUndo}
  <div class="queue-edit-feedback">
    <span role="status">已移除歌曲</span>
    <button type="button" onclick={queueEdits.undo}>撤销</button>
  </div>
{/if}
<style>
  .queue-edit-feedback { display: flex; align-items: center; gap: 8px; padding: 10px 16px; background: var(--bg-surface); border-bottom: 1px solid var(--border); font-size: 13px; }
  .queue-edit-feedback span { flex: 1; color: var(--text-secondary); }
  .queue-edit-feedback button { border: 0; padding: 8px; border-radius: var(--radius-sm); font: inherit; background: var(--bg-hover); color: var(--accent); cursor: pointer; }
  .queue-edit-feedback button.danger { color: var(--danger); }
</style>
