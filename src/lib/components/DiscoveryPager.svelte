<script lang="ts" generics="Item">
  import type { Snippet } from 'svelte'

  let { items, pageSize, title, label, children }: {
    items: Item[]
    pageSize: number
    title: string
    label: string
    children: Snippet<[Item[]]>
  } = $props()

  const count = $derived(Math.max(1, Math.ceil(items.length / pageSize)))
  let drag: { pointerId: number; x: number; y: number; start: number; moved: boolean } | null = null
  let suppressClick = false

  function goToPage(rail: HTMLElement, page: number): void {
    rail.scrollTo({
      left: Math.max(0, Math.min(count - 1, page)) * rail.clientWidth,
      behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth',
    })
  }

  function keyScroll(event: KeyboardEvent & { currentTarget: HTMLDivElement }): void {
    if (count < 2 || event.target !== event.currentTarget || !['ArrowLeft', 'ArrowRight'].includes(event.key)) return
    const rail = event.currentTarget
    event.preventDefault()
    goToPage(rail, Math.round(rail.scrollLeft / rail.clientWidth) + (event.key === 'ArrowLeft' ? -1 : 1))
  }

  function startDrag(event: PointerEvent & { currentTarget: HTMLDivElement }): void {
    suppressClick = false
    if (count < 2 || event.pointerType !== 'mouse' || event.button !== 0) return
    drag = { pointerId: event.pointerId, x: event.clientX, y: event.clientY, start: event.currentTarget.scrollLeft, moved: false }
  }

  function moveDrag(event: PointerEvent & { currentTarget: HTMLDivElement }): void {
    if (!drag || drag.pointerId !== event.pointerId) return
    const dx = drag.x - event.clientX
    const rail = event.currentTarget
    if (!drag.moved) {
      const dy = Math.abs(drag.y - event.clientY)
      if (dy > Math.abs(dx) && dy >= 8) { drag = null; return }
      if (Math.abs(dx) < 8) return
      drag.moved = true
      rail.dataset.dragging = ''
      rail.setPointerCapture(event.pointerId)
    }
    event.preventDefault()
    rail.scrollLeft = drag.start + dx
  }

  function finishDrag(event: PointerEvent & { currentTarget: HTMLDivElement }): void {
    if (!drag || drag.pointerId !== event.pointerId) return
    const { start, x, moved } = drag
    drag = null
    if (!moved) return
    const rail = event.currentTarget
    const distance = x - event.clientX
    const initial = Math.round(start / rail.clientWidth)
    const next = event.type === 'pointerup' && Math.abs(distance) >= Math.min(64, rail.clientWidth * .2)
      ? initial + Math.sign(distance) : initial
    delete rail.dataset.dragging
    suppressClick = true
    goToPage(rail, next)
  }

  function preventDragClick(event: MouseEvent): void {
    if (!suppressClick || !event.detail) return
    suppressClick = false
    event.preventDefault()
    event.stopPropagation()
  }
</script>

<section class="music-discovery-section" aria-label={label}>
  <div class="music-section-head"><h2>{title}</h2></div>

  <!-- svelte-ignore a11y_no_noninteractive_tabindex, a11y_no_noninteractive_element_interactions (The scroll area keeps its group semantics and can receive keyboard focus for arrow navigation.) -->
  <div
    class="discover-page-rail"
    class:scrollable={count > 1}
    role="group"
    aria-label={`横向浏览${label}`}
    tabindex={count > 1 ? 0 : undefined}
    onkeydown={keyScroll}
    onpointerdown={startDrag}
    onpointermove={moveDrag}
    onpointerup={finishDrag}
    onpointercancel={finishDrag}
    onlostpointercapture={finishDrag}
    onpointerleave={() => { if (!drag?.moved) drag = null }}
    ondragstart={(event) => { if (drag) event.preventDefault() }}
    onclickcapture={preventDragClick}
  >
    {#each Array(count) as _, index (index)}
      <div class="discover-page">
        {@render children(items.slice(index * pageSize, (index + 1) * pageSize))}
      </div>
    {/each}
  </div>
</section>

<style>
  .discover-page-rail {
    display: grid; grid-auto-flow: column; grid-auto-columns: 100%; align-items: start;
    min-width: 0; overflow-x: auto; overscroll-behavior-x: contain; scrollbar-width: none;
    scroll-snap-type: x mandatory; touch-action: auto;
  }
  .discover-page-rail::-webkit-scrollbar { display: none; }
  .discover-page-rail:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--radius-sm); }
  .discover-page { min-width: 0; scroll-snap-align: start; }
  .discover-page-rail:global([data-dragging]) { scroll-snap-type: none; user-select: none; }
  @media (hover: hover) and (pointer: fine) {
    .discover-page-rail.scrollable { cursor: grab; }
    .discover-page-rail:global([data-dragging]), .discover-page-rail :global([data-dragging] *) { cursor: grabbing; }
  }
</style>
