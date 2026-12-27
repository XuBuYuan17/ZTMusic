<script lang="ts">
  import type { Snippet } from 'svelte'

  interface Props {
    /** 正面内容：封面图 / 角标 / 底部文字，都印在封套正面 */
    children: Snippet
  }

  let { children }: Props = $props()
</script>

<!--
  唱片封套的实体材质：正/背两面 + 背后一块错位的实体板做厚度（CSS 3D，无额外重绘层）。
  不做四个侧面：在 10° 的视角下侧面只会投影成 1px 的深色硬线，看起来像描边而不是厚度。
  只负责「这块封套本身」的角度；排列/滑动/抬升仍然是外层元素的 transform，
  两层分开才不会互相覆盖。
-->
<div class="material">
  <div class="plate">
    <div class="face front">
      {@render children()}
      <div class="light" aria-hidden="true"></div>
    </div>
    <div class="face back" aria-hidden="true"></div>
  </div>
</div>

<style>
  .material {
    --mat-depth: 7px;
    --mat-radius: var(--radius-md);
    --mat-rx: 5deg;
    --mat-ry: 0deg;
    --mat-duration: 420ms;
    --mat-ease: cubic-bezier(.22, .7, .28, 1);
    /* 侧面/背面：深色主题抬一点灰当边光（纯黑在深色页面里等于没有厚度），
       浅色主题压深当背光那一刀 —— 两边都要和页面背景拉开对比 */
    --mat-edge: var(--border-strong);
    --mat-sheen: .14;

    position: relative;
    width: 100%;
    aspect-ratio: 1;
    perspective: 900px;
    perspective-origin: 50% 42%;
    isolation: isolate;
  }
  /* 小卡片上同样的角度会显得歪得更狠，收一点；厚度也跟着略减 */
  @media (max-width: 560px) {
    .material { --mat-rx: 3deg; --mat-depth: 6px; }
  }

  /* 接触阴影 + 背后那块「实体」：硬边的偏移比模糊阴影更像有厚度的板子。
     板子比封面往里缩 4px，再往右下错 2px，所以只会在右下露出约 4px 的厚度，
     左上不会勾出一圈描边 */
  .material::before {
    content: '';
    position: absolute;
    inset: 4px;
    border-radius: var(--radius-md);
    background: var(--mat-edge);
    box-shadow: 0 2px 3px rgb(0 0 0 / .26), 2px 5px 8px rgb(0 0 0 / .18), 4px 9px 18px rgb(0 0 0 / .12);
    transform: translate(2px, 2px);
  }

  .plate {
    position: absolute;
    inset: 0;
    transform-style: preserve-3d;
    transform: rotateX(var(--mat-rx)) rotateY(var(--mat-ry));
    transition: transform var(--mat-duration) var(--mat-ease);
  }

  .face { position: absolute; border-radius: var(--radius-md); backface-visibility: hidden; }

  .front {
    inset: 0;
    display: grid;
    place-items: center;
    overflow: hidden;
    background: var(--bg-elevated);
    color: var(--text-tertiary);
    transform: translateZ(calc(var(--mat-depth) / 2));
  }
  /* 正面内容铺满整块封套：把外面卡片的图片边距/边框在这里统一收掉。
     选择器带上 .material 才压得过 explore.css 里 .music-discovery .music-cover-card 那套 */
  .material .front :global(img),
  .material .front :global(.music-cover-placeholder) {
    display: block;
    width: 100%;
    height: 100%;
    margin: 0;
    border: 0;
    border-radius: 0;
    object-fit: cover;
  }
  .material .front :global(.music-cover-placeholder) { display: grid; place-items: center; }

  /* 哑光表面：左上一点柔光，右下压暗，边缘一圈极淡的内描边当封套的裁切边 */
  .light {
    position: absolute;
    inset: 0;
    border-radius: inherit;
    pointer-events: none;
    background:
      linear-gradient(145deg, rgb(255 255 255 / var(--mat-sheen)) 0%, rgb(255 255 255 / .03) 24%, transparent 46%, rgb(0 0 0 / .04) 74%, rgb(0 0 0 / .12) 100%);
    box-shadow:
      inset 0 1px 1px rgb(255 255 255 / .2),
      inset 1px 0 1px rgb(255 255 255 / .07),
      inset 0 -1px 2px rgb(0 0 0 / .26),
      inset -1px 0 1px rgb(0 0 0 / .16);
    transition: opacity var(--mat-duration) var(--mat-ease);
  }

  .back {
    inset: 0;
    background: var(--mat-edge);
    transform: translateZ(calc(var(--mat-depth) / -2)) rotateY(180deg);
  }

  /* 悬停只做克制的抬升 + 抬一点角度：不缩放、不左右转，避免卡片像被推来推去 */
  @media (hover: hover) and (pointer: fine) {
    .material:hover .plate {
      transform: translateY(-3px) rotateX(6.5deg);
    }
    .material:hover .light { opacity: .94; }
  }

  /* 按下要立刻回应：时间常数单独收短，不做回弹 */
  .material:active .plate {
    transform: translateY(0) rotateX(5deg) scale(.994);
    transition-duration: 130ms;
  }

  /* 浅色主题：侧面是「背光的那一刀」，要比页面深但不用纯黑，否则像描了粗边 */
  :global([data-theme='light']) .material {
    --mat-edge: var(--border-strong);
    --mat-sheen: .1;
  }
  @supports (color: color-mix(in srgb, red, blue)) {
    .material { --mat-edge: color-mix(in srgb, var(--bg-elevated) 40%, #7a7a82); }
    :global([data-theme='light']) .material { --mat-edge: color-mix(in srgb, var(--bg-elevated) 30%, #4a4a50); }
  }
  :global([data-theme='light']) .material::before {
    box-shadow: 0 2px 3px rgb(0 0 0 / .16), 2px 5px 8px rgb(0 0 0 / .1), 4px 9px 16px rgb(0 0 0 / .05);
  }

  @media (prefers-reduced-motion: reduce) {
    .plate, .light { transition: none; }
    .material:hover .plate,
    .material:active .plate { transform: rotateX(var(--mat-rx)) rotateY(var(--mat-ry)); }
  }
</style>
