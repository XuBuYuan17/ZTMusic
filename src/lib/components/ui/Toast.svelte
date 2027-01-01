<script lang="ts">
  import { fly } from 'svelte/transition'
  import { reducedMotion } from '../../app/desktop-motion.ts'
  import { toast } from '../../stores/toast.svelte.ts'
</script>

{#if toast.visible}
  <button class="toast toast--{toast.type}" type="button" onclick={toast.hide} in:fly={{ y: 10, opacity: 0, duration: reducedMotion() ? 0 : 220 }} out:fly={{ y: 8, opacity: 0, duration: reducedMotion() ? 0 : 160 }}>
    <span>{toast.message}</span>
  </button>
{/if}

<style>
  .toast {
    position: fixed;
    bottom: calc(120px + env(safe-area-inset-bottom, 0px));
    left: 50%;
    translate: -50% 0;
    z-index: 9999;
    padding: 10px 20px;
    border-radius: var(--radius-xl);
    border: none;
    font-family: inherit;
    font-size: 14px;
    font-weight: 500;
    color: #fff;
    background: rgba(0, 0, 0, 0.9);
    box-shadow: 0 4px 20px rgba(0, 0, 0, 0.3);
    cursor: pointer;
    max-width: 80vw;
    text-align: center;
  }

  .toast--success { background: rgba(52, 199, 89, 0.92); }
  .toast--error { background: rgba(255, 59, 48, 0.92); }
  .toast--warning { background: rgba(255, 159, 10, 0.92); }
  .toast--info { background: rgba(0, 0, 0, 0.85); }

  .toast span {
    display: block;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
</style>
