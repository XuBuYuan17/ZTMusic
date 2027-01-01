<div class="launch-logo" aria-hidden="true">
  <svg viewBox="0 0 200 200" class="logo-core-svg" aria-label="ZTMusic Gohei Play Icon">
    <g class="knot-spark">
      <path d="M88 45 L89.5 55.5 L100 57 L89.5 58.5 L88 69 L86.5 58.5 L76 57 L86.5 55.5 Z" fill="var(--launch-accent)" />
    </g>

    <g class="staff-group">
      <circle class="staff-arc" cx="100" cy="100" r="82" fill="none" stroke="var(--launch-accent)" stroke-width="1" stroke-dasharray="16 8 4 8" stroke-linecap="round" />
      <circle class="staff-arc" cx="100" cy="100" r="74" fill="none" stroke="var(--launch-line)" stroke-width="0.9" stroke-dasharray="28 12" stroke-linecap="round" />
    </g>

    <g class="acoustic-cuts">
      <rect class="acoustic-bar bar-d1" x="148" y="88" width="22" height="2" rx="1" fill="var(--launch-accent)" />
      <rect class="acoustic-bar bar-d2" x="158" y="99" width="28" height="2.4" rx="1.2" fill="var(--launch-accent)" />
      <rect class="acoustic-bar bar-d3" x="148" y="110" width="18" height="2" rx="1" fill="var(--launch-accent)" />
      <rect class="acoustic-bar bar-d4" x="18" y="99" width="20" height="2" rx="1" fill="var(--launch-accent)" opacity="0.7" />
    </g>

    <g class="play-mask-group">
      <path class="play-solid"
        d="M76 56
           C76 49.2, 83.4 45.2, 89.2 48.6
           L153 93.2
           C158.4 96.8, 158.4 103.2, 153 106.8
           L89.2 151.4
           C83.4 154.8, 76 150.8, 76 144 Z" />
      <path class="play-cutout"
        d="M93.5 84
           C93.5 80.7, 97.1 78.8, 99.9 80.6
           L122.5 96.8
           C124.8 98.5, 124.8 101.5, 122.5 103.2
           L99.9 119.4
           C97.1 121.2, 93.5 119.3, 93.5 116 Z" />
    </g>

    <g class="shide-collection">
      <g class="shide-layer shide-3">
        <rect x="52.5" y="114.5" width="41" height="17" rx="3.8" transform="rotate(-38 73 123)" class="shide-paper" stroke-width="2.6" stroke-linejoin="round" />
      </g>
      <g class="shide-layer shide-2">
        <rect x="52.5" y="92" width="41" height="17" rx="3.8" transform="rotate(-38 73 100.5)" class="shide-paper" stroke-width="2.6" stroke-linejoin="round" />
      </g>
      <g class="shide-layer shide-1">
        <rect x="52.5" y="69.5" width="41" height="17" rx="3.8" transform="rotate(-38 73 78)" class="shide-paper" stroke-width="2.6" stroke-linejoin="round" />
      </g>
    </g>

    <g class="knot-top">
      <line class="knot-stroke" x1="88" y1="57" x2="81.5" y2="71.5" stroke-width="2.3" stroke-linecap="round" />
      <path class="knot-stroke" d="M88 57 C77.5 49, 72.5 59, 80 62.5 C83.5 64, 86 61, 88 57" fill="none" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" />
      <path class="knot-stroke" d="M88 57 C85 46, 81.5 42.5, 78.5 41" fill="none" stroke-width="2" stroke-linecap="round" />
      <path class="knot-stroke" d="M88 57 C95 49.5, 102 47, 107 46.5" fill="none" stroke-width="2" stroke-linecap="round" />
      <path class="knot-stroke" d="M88 57 C95.5 55.5, 101.5 56.5, 106.5 58.5" fill="none" stroke-width="2" stroke-linecap="round" />
      <circle cx="88" cy="57" r="2.7" fill="var(--launch-accent)" />
    </g>
  </svg>
</div>

<style>
  .launch-logo { width: min(72vw, 40vh, 300px); aspect-ratio: 1; perspective: 720px; transform-style: preserve-3d; }
  .logo-core-svg { display: block; width: 100%; height: 100%; overflow: visible; transition: transform 320ms var(--launch-ease-out-expo); will-change: transform; }
  .shide-paper { fill: var(--launch-paper-fill); stroke: var(--launch-accent); transition: fill 300ms ease, stroke 300ms ease; }
  .play-solid { fill: var(--launch-accent); }
  .play-cutout { fill: var(--launch-paper); }
  .knot-stroke { stroke: var(--launch-accent); }

  .knot-spark { opacity: 0; transform: scale(0); transform-box: fill-box; transform-origin: center; }
  .staff-arc { stroke-dasharray: 260; stroke-dashoffset: 260; opacity: 0; transform-box: fill-box; transform-origin: center; }
  .acoustic-bar { opacity: 0; transform-box: fill-box; transform-origin: center; }
  .play-mask-group { opacity: 0; clip-path: polygon(0% 0%, 0% 0%, 0% 100%, 0% 100%); transform: translate(-10px, 6px); transform-box: fill-box; transform-origin: center; }
  .shide-layer { opacity: 0; transform-box: fill-box; transform-origin: 78% 15%; }
  .knot-top { opacity: 0; transform-box: fill-box; transform-origin: 88px 57px; }

  :global(.launch-animation.stage-1) .knot-spark { animation: launch-spark 280ms var(--launch-ease-out-expo) 230ms forwards; }
  :global(.launch-animation.stage-1) .knot-top { animation: launch-knot 260ms var(--launch-ease-snap) 240ms forwards; }

  :global(.launch-animation.stage-2) .knot-top { opacity: 1; transform: scale(1) rotate(0deg); }
  :global(.launch-animation.stage-2) .play-mask-group { opacity: 1; animation: launch-play-slice 520ms var(--launch-ease-out-expo) 30ms forwards; }
  :global(.launch-animation.stage-2) .shide-1 { animation: launch-origami 500ms var(--launch-ease-snap) 70ms forwards; }
  :global(.launch-animation.stage-2) .shide-2 { animation: launch-origami 500ms var(--launch-ease-snap) 150ms forwards; }
  :global(.launch-animation.stage-2) .shide-3 { animation: launch-origami 500ms var(--launch-ease-snap) 230ms forwards; }

  :global(.launch-animation.stage-3) .knot-top,
  :global(.launch-animation.stage-3) .shide-layer,
  :global(.launch-animation.stage-4) .knot-top,
  :global(.launch-animation.stage-4) .shide-layer { opacity: 1; transform: none; }
  :global(.launch-animation.stage-3) .play-mask-group,
  :global(.launch-animation.stage-4) .play-mask-group { opacity: 1; clip-path: polygon(-20% -20%, 130% -20%, 130% 130%, -20% 130%); transform: none; }
  :global(.launch-animation.stage-3) .logo-core-svg { animation: launch-recoil 380ms var(--launch-ease-snap) both; }
  :global(.launch-animation.stage-3) .staff-arc { opacity: 1; animation: launch-staff 620ms var(--launch-ease-out-expo) both; }
  :global(.launch-animation.stage-3) .acoustic-bar { animation: launch-bar 460ms var(--launch-ease-out-expo) both; }
  :global(.launch-animation.stage-3) .bar-d1 { animation-delay: 20ms; }
  :global(.launch-animation.stage-3) .bar-d2 { animation-delay: 70ms; }
  :global(.launch-animation.stage-3) .bar-d3 { animation-delay: 120ms; }
  :global(.launch-animation.stage-3) .bar-d4 { animation-delay: 170ms; }

  :global(.launch-animation.stage-4) .logo-core-svg { transform: translateY(-16px) scale(0.92); }
  :global(.launch-animation.stage-4) .staff-arc { opacity: 0.28; stroke-dashoffset: 0; animation: launch-arc-spin 28s linear infinite; }

  :global(.launch-animation.launch-quick) .knot-spark { opacity: 0; animation: none; }
  :global(.launch-animation.launch-quick) .knot-top,
  :global(.launch-animation.launch-quick) .shide-layer { opacity: 1; transform: none; animation: none; }
  :global(.launch-animation.launch-quick) .play-mask-group { opacity: 1; clip-path: polygon(-20% -20%, 130% -20%, 130% 130%, -20% 130%); transform: none; animation: none; }
  :global(.launch-animation.launch-quick) .staff-arc { opacity: 0.28; stroke-dashoffset: 0; transform: none; animation: none; }
  :global(.launch-animation.launch-quick) .acoustic-bar { opacity: 0.38; transform: scaleX(1); animation: none; }
  :global(.launch-animation.launch-quick) .logo-core-svg { transform: translateY(-16px) scale(0.92); transition: none; }

  @keyframes launch-spark {
    0% { opacity: 0; transform: scale(0.2) rotate(0deg); }
    35% { opacity: 1; transform: scale(1.25) rotate(12deg); }
    100% { opacity: 0; transform: scale(2.2) rotate(45deg); }
  }
  @keyframes launch-knot {
    0% { opacity: 0; transform: scale(0.4) rotate(-18deg); }
    100% { opacity: 1; transform: scale(1) rotate(0deg); }
  }
  @keyframes launch-play-slice {
    0% { opacity: 1; clip-path: polygon(0% 0%, 10% 0%, 0% 100%, 0% 100%); transform: translate(-10px, 6px); }
    100% { opacity: 1; clip-path: polygon(-20% -20%, 130% -20%, 130% 130%, -20% 130%); transform: none; }
  }
  @keyframes launch-origami {
    0% { opacity: 0; transform: perspective(600px) rotateY(-82deg) rotateX(24deg) translateX(8px) scale(0.86); }
    60% { opacity: 1; transform: perspective(600px) rotateY(14deg) rotateX(-6deg) translateX(-2px) scale(1.03); }
    100% { opacity: 1; transform: perspective(600px) rotateY(0deg) rotateX(0deg) translateX(0) scale(1); }
  }
  @keyframes launch-recoil {
    0% { transform: scale(1); }
    35% { transform: scale(1.065); }
    100% { transform: scale(1); }
  }
  @keyframes launch-staff {
    0% { stroke-dashoffset: 260; opacity: 0; transform: scale(0.72) rotate(-25deg); }
    40% { opacity: 0.9; stroke-dashoffset: 90; transform: scale(0.92) rotate(-8deg); }
    100% { stroke-dashoffset: 0; opacity: 0.55; transform: scale(1) rotate(0deg); }
  }
  @keyframes launch-bar {
    0% { opacity: 0; transform: scaleX(0.1) translateX(-8px); }
    35% { opacity: 1; transform: scaleX(1.35) translateX(6px); }
    100% { opacity: 0.38; transform: scaleX(1) translateX(0); }
  }
  @keyframes launch-arc-spin {
    from { transform: rotate(0deg); }
    to { transform: rotate(360deg); }
  }
</style>
