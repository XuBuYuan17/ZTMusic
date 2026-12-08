# Motion system — phase 1
Existing Motion spring controller, Svelte transitions, WAAPI, and CSS have different jobs. Unify named roles before changing calibrated geometry.
- motion-tokens.ts: desktop press/release/menu/panel/page, mobile sheet enter/exit/backdrop, navigation, lyrics cover/content, gesture return and player surface spring. Existing exports remain compatible. Preserve durations and curves.
- Central reduced-motion query is evaluated at call time; no global listener or initialization. Desktop pageMotion cancels a previous animation on navigation to mobile layout.
- PlayerMoreMenu already receives the mobileSheet transition through desktopPanel and a fade on the backdrop. Remove its redundant queue-slide-up animation and the legacy Android fallback on that specific panel/backdrop. Other fallback panels remain unchanged until measured.
- Do not alter cover geometry, spring response, edge-return thresholds, audio engine or dependencies. CSS feedback tokens still exist separately for ordinary controls. Desktop transition lifetime and other overlapping fallback effects need a later audit.
- Tests: token alias identity and values, live reduced-motion preference, pageMotion cancellation. Measure Android and Windows actual motion, backdrop and grabber, rapid open/close, gesture cancellation and narrow desktop layout. No native benchmark in this commit.
