<script lang="ts">
  let { label, checked, disabled = false, onToggle, onText = '开', offText = '关' }: {
    label: string
    checked: boolean
    disabled?: boolean
    onToggle: () => void
    onText?: string
    offText?: string
  } = $props()
</script>

<!-- Space must toggle the switch, not reach the window play/pause shortcut. -->
<button class="m-switch" type="button" role="switch" class:on={checked} aria-label={label}
  aria-checked={checked} {disabled} onclick={onToggle}
  onkeydown={(event) => { if (event.key === ' ') event.stopPropagation() }}>
  <span>{checked ? onText : offText}</span>
</button>

<style>
  .m-switch { position: relative; flex: 0 0 52px; width: 52px; height: 44px; padding: 0; border: 0; border-radius: var(--radius-sm); background: transparent; }
  .m-switch::before { content: ''; position: absolute; inset: 6px 0; border-radius: 999px; background: color-mix(in srgb, var(--text-secondary) 28%, transparent); transition: background 160ms; }
  .m-switch::after { content: ''; position: absolute; left: 3px; top: 9px; width: 26px; height: 26px; border-radius: 50%; background: #fff; box-shadow: 0 1px 3px rgb(0 0 0 / .18); transition: transform 160ms; }
  .m-switch.on::before { background: var(--md-primary); }
  .m-switch.on::after { transform: translateX(20px); }
  .m-switch span { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); }
  .m-switch:focus-visible { outline: 2px solid var(--md-primary); outline-offset: 2px; }
  .m-switch:disabled { opacity: .48; cursor: default; }
  @media (prefers-reduced-motion: reduce) { .m-switch::before, .m-switch::after { transition: none; } }
</style>
