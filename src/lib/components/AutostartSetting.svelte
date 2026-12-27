<script lang="ts">
  import { onMount } from 'svelte'
  import { invoke } from '@tauri-apps/api/core'
  import { isTauriDesktop } from '../utils/runtime.ts'
  import ToggleSwitch from './ui/ToggleSwitch.svelte'

  const desktop = isTauriDesktop()
  let enabled = $state(false)
  let busy = $state(false)
  let error = $state('')

  async function refresh(): Promise<void> {
    if (!desktop) return
    try {
      enabled = await invoke<boolean>('plugin:autostart|is_enabled')
    } catch {
      error = '读取开机自启动状态失败'
    }
  }

  async function toggle(): Promise<void> {
    if (busy || !desktop) return
    busy = true
    error = ''
    try {
      await invoke(enabled ? 'plugin:autostart|disable' : 'plugin:autostart|enable')
      enabled = await invoke<boolean>('plugin:autostart|is_enabled')
    } catch (e) {
      error = e instanceof Error && e.message ? e.message : '设置开机自启动失败'
    } finally {
      busy = false
    }
  }

  onMount(() => { void refresh() })
</script>

<div class="autostart-row">
  <div class="autostart-copy">
    <strong>开机自启动</strong>
    <span>{desktop ? '登录系统后自动启动哲听' : '仅桌面应用可用'}</span>
    {#if error}<span class="autostart-error" role="alert">{error}</span>{/if}
  </div>
  <ToggleSwitch label="开机自启动" checked={enabled} disabled={busy || !desktop} onToggle={() => void toggle()} />
</div>

<style>
  .autostart-row { position: relative; box-sizing: border-box; min-height: 52px; display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 10px 16px; }
  .autostart-row::before { content: ''; position: absolute; top: 0; left: 16px; right: 0; height: 1px; background: var(--border); pointer-events: none; }
  .autostart-copy { min-width: 0; flex: 1; display: grid; gap: 4px; overflow-wrap: anywhere; }
  .autostart-copy strong { font-size: 1.0625rem; line-height: 1.4; font-weight: 400; }
  .autostart-copy span { color: var(--text-secondary); font-size: .8125rem; line-height: 1.5; }
  .autostart-copy .autostart-error { color: var(--danger); }
</style>
