# Library profile — responsive visual slot
- Existing LibraryAccountCard remains the sole account card for both shells. No new data fetching or changes to the player engine.
- Card container width >=720px: 58:42 identity/statistics and visual area; below this width the same slot becomes a background with a theme-aware scrim. Social counts remain visible and wrap.
- Preserve default NetEase, custom local image and user-authored HTML. Add optional simulated spectrum (16 transform-only bars), and existing cover-color PlayerBackground. Keep prior stored mode defaults.
- Visual activity depends on route, viewport intersection, document visibility, playback and reduced motion. HTML iframe unmounts offscreen or in reduced motion; its animation restarts when remounted. Existing sandbox retained without extra privileges; not a comprehensive review of Tauri IPC or external network access.
- Test 320/360/390/480/719/720/860px card widths, both themes, long names, missing counts, unavailable artwork, pause/loading, return from another route, reduced motion, and custom background modes. Actual visual/native validation is still required.
