<script lang="ts">
  let { size = 28 }: { size?: number } = $props()
</script>

<span class="loading-indicator" style={`--indicator-size: ${size}px`} aria-hidden="true">
  <svg viewBox="0 0 32 32" fill="none">
    <circle class="disc-track" cx="16" cy="16" r="12" />
    <g class="disc-orbit">
      <circle class="disc-arc" cx="16" cy="16" r="12" />
      <path class="disc-groove" d="M16 7.5a8.5 8.5 0 0 1 8.5 8.5" />
    </g>
    <circle class="disc-core-ring" cx="16" cy="16" r="4.1" />
    <circle class="disc-core" cx="16" cy="16" r="1.65" />
  </svg>
</span>

<style>
  .loading-indicator {
    display: inline-grid;
    place-items: center;
    width: var(--indicator-size);
    height: var(--indicator-size);
    flex: 0 0 auto;
    color: currentColor;
  }
  svg { display: block; width: 100%; height: 100%; overflow: visible; }
  .disc-track { stroke: currentColor; stroke-width: 1.6; opacity: .16; }
  .disc-orbit {
    transform-origin: 16px 16px;
    animation: disc-orbit 1.15s linear infinite;
  }
  .disc-arc {
    stroke: currentColor;
    stroke-width: 2.1;
    stroke-linecap: round;
    stroke-dasharray: 43 33;
    opacity: .9;
  }
  .disc-groove {
    stroke: currentColor;
    stroke-width: 1;
    stroke-linecap: round;
    opacity: .35;
  }
  .disc-core-ring {
    fill: none;
    stroke: currentColor;
    stroke-width: 1.2;
    opacity: .58;
    transform-origin: 16px 16px;
    animation: disc-breathe 1.45s ease-in-out infinite;
  }
  .disc-core { fill: currentColor; opacity: .92; }
  @keyframes disc-orbit { to { transform: rotate(360deg); } }
  @keyframes disc-breathe { 50% { transform: scale(.78); opacity: .28; } }
  @media (prefers-reduced-motion: reduce) {
    .disc-orbit, .disc-core-ring { animation: none; }
  }
</style>
