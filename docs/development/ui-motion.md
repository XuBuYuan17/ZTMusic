# Motion system — phase 1
Existing Motion spring controller, Svelte transitions, WAAPI, and CSS have different jobs. Unify named roles before changing calibrated geometry.
- motion-tokens.ts: desktop press/release/menu/panel/page, mobile sheet enter/exit/backdrop, navigation, lyrics cover/content, gesture return and player surface spring. Existing exports remain compatible. Preserve durations and curves.
- Central reduced-motion query is evaluated at call time; no global listener or initialization. Desktop pageMotion cancels a previous animation on navigation to mobile layout.
- PlayerMoreMenu already receives the mobileSheet transition through desktopPanel and a fade on the backdrop. Remove its redundant queue-slide-up animation and the legacy Android fallback on that specific panel/backdrop. Other fallback panels remain unchanged until measured.
- Do not alter cover geometry, spring response, edge-return thresholds, audio engine or dependencies. CSS feedback tokens still exist separately for ordinary controls. Desktop transition lifetime and other overlapping fallback effects need a later audit.
- Tests: token alias identity and values, live reduced-motion preference, pageMotion cancellation. Measure Android and Windows actual motion, backdrop and grabber, rapid open/close, gesture cancellation and narrow desktop layout. No native benchmark in this commit.

## Phase 2 — gesture lifecycle
- Guard delayed dismissal and rebound completions by gesture generation, invalidated on pointer restart and teardown. A navigation import also checks the originating gesture before invoking goBack.
- Desktop press feedback follows the owning pointer, resets on window blur, and skips release animations for detached nodes or reduced motion. Mini lyric changes invalidate stale animations even if the next track has identical text; detached mode changes release temporary styles.
- Preserve all timing and geometry; tests exercise queued completion after teardown, new drag during previous rebound, and detached mode cleanup. Real WebView verification remains necessary.
