# Rendering performance — first measured iteration
- Word lyric rAF loops now stop on document visibility changes and resume from the current engine time. No audio clock/output changes; the loop is still 30 Hz while visible and playing.
- Aurora retains its two-layer 1100ms crossfade. Hide the inactive subtree only after its opacity transition, and skip a crossfade when final render colors are identical. No palette or artwork geometry changes. No claim of measured GPU memory savings.
- Frame diagnostics schema 2 adds per-interaction windows of up to 800ms (cut by next marker or sampling end). Existing aggregate stats, markers and slow intervals retained; bounded storage, no additional continuous sampling outside explicit capture. A frame interval is assigned by its ending callback timestamp; overlapping work cannot be causally attributed to one component.
- Large mobile song tables already have content-visibility and stable keys; do not introduce full virtualization without measurement, keyboard/scroll/drag validation.
- Test plan: compare identical songs, player background settings and device refresh rates. Settings > advanced > frame diagnostics, start 20s capture, switch cover/lyrics, open/close menu, swipe back from playlist. Compare P95, slow intervals, and interaction windows with baseline. rAF is not actual displayed FPS/GPU time.

## Phase 2 — queue and cached lists
- Queue initial scroll uses a cancellable double-frame layout task, invalidated on close or effect replacement. Respect reduced-motion preference and reuse shared sheet handle/timing.
- SongList registers global long-press listeners only if menu behavior exists; validates captured row identity, connectedness and inert ancestor at dispatch. Pagination callback also checks connectedness and inert ancestor. Hidden cached page cannot trigger these callbacks. Existing lazy artwork and offscreen playlist row containment remain unchanged.
- Remove permanent will-change promotion hint from the legacy mobile panel fallback, preserving animation and transform origin. Actual layer allocation is browser-dependent; profile on real devices.
- No virtualization, queue data model changes, or global blur removal. Regression tests for cancellation and static integration; native scroll/drag and GPU validation pending.
