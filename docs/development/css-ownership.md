# Global CSS ownership
The app currently loads 29 global stylesheets in a fixed order through src/main.js. This is a legacy cascade contract, not a complete cascade-layer system. The new css-ownership test locks that order; deliberate reorderings must be paired with browser regression checks.

| Owner | Responsibility |
| --- | --- |
| app.css | reset, theme, tokens, fonts |
| styles/shell.css, wallpaper.css, player-bar.css | shell, wallpaper and dock |
| styles/content.css, library.css, explore.css, home.css, search-overlay.css | shared feature layout |
| styles/lyrics.css and styles/lyrics/* | player layout and shared lyrics styles |
| app-pc.css, desktop-system.css, product-polish.css | desktop adaptation and finishing |
| app-mobile.css | mobile shell, safe area and theme aliases |
| styles/mobile/responsive.css | legacy responsive bridge |
| styles/mobile/{lyrics,artist,playlist-layout,playlist-motion,action-panels,interaction-polish,library-appearance,search}.css | feature-specific mobile adaptations, in existing import order |
| component scoped styles | new component visuals; parent controls geometry via tokens |

Phase 1: retire old liked/recent/cloud state selectors from responsive.css after the PageState migration, remove duplicate handle min-height and a compiler-reported unused song-menu folder rule. Preserve all existing import positions, live panel geometry and theme values. Fix CloudDisk null cache guard before further changes. No new important rules. The existing handle cascade has competing specificity; do not collapse it until computed geometry is compared on desktop/mobile and actual devices. The test is an order guard, not a proof of visual equivalence. Do not introduce @layer piecemeal: unlayered and layered declarations have different precedence. Next: baseline screenshots/computed styles, then move confirmed ownership conflicts incrementally.
