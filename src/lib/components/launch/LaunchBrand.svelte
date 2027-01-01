<div class="launch-brand" aria-hidden="true">
  <div class="brand-zt-wrap"><span class="brand-zt">ZTMusic</span></div>
  <div class="brand-sub">
    <span class="brand-cn">哲听</span>
    <span class="seal-stamp"><span>哲</span><span>音</span></span>
  </div>
</div>

<style>
  .launch-brand { display: grid; justify-items: center; gap: 8px; text-align: center; color: var(--launch-ink); }
  .brand-zt-wrap { overflow: hidden; padding-bottom: 2px; }
  .brand-zt { display: block; font-size: clamp(22px, 6vw, 26px); font-weight: 500; line-height: 1.15; letter-spacing: 0.16em; padding-left: 0.16em; opacity: 0; transform: translateY(105%) scaleX(1.45); transform-origin: left center; }
  .brand-sub { display: flex; align-items: center; justify-content: center; gap: 10px; }
  .brand-cn { font-family: 'Noto Serif SC', 'Songti SC', serif; font-size: 16px; letter-spacing: 0.28em; padding-left: 0.28em; opacity: 0; transform: translateY(10px); }
  .seal-stamp { display: flex; flex-direction: column; align-items: center; justify-content: center; padding: 2px 3px; border: 1px solid var(--launch-accent); border-radius: 2px; color: var(--launch-accent); font-family: 'Noto Serif SC', 'Songti SC', serif; font-size: 8px; line-height: 1; opacity: 0; transform: scale(1.7) rotate(-14deg); }
  .seal-stamp span + span { margin-top: 1px; }

  :global(.launch-animation.stage-4) .brand-zt { animation: launch-zt-in 440ms var(--launch-ease-out-expo) 40ms forwards; }
  :global(.launch-animation.stage-4) .brand-cn { animation: launch-cn-in 380ms var(--launch-ease-out-quint) 140ms forwards; }
  :global(.launch-animation.stage-4) .seal-stamp { animation: launch-seal-in 340ms var(--launch-ease-snap) 240ms forwards; }

  :global(.launch-animation.launch-quick) .brand-zt,
  :global(.launch-animation.launch-quick) .brand-cn,
  :global(.launch-animation.launch-quick) .seal-stamp { opacity: 1; transform: none; animation: none; }

  @keyframes launch-zt-in {
    0% { opacity: 0; transform: translateY(105%) scaleX(1.45); }
    100% { opacity: 1; transform: translateY(0) scaleX(1); }
  }
  @keyframes launch-cn-in {
    0% { opacity: 0; transform: translateY(10px); }
    100% { opacity: 1; transform: translateY(0); }
  }
  @keyframes launch-seal-in {
    0% { opacity: 0; transform: scale(1.7) rotate(-14deg); }
    100% { opacity: 1; transform: scale(1) rotate(0deg); }
  }
</style>
