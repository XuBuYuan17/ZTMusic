# Library profile — responsive visual slot
- Existing LibraryAccountCard remains the sole account card for both shells. No new data fetching or changes to the player engine.
- Card container width >=720px: 58:42 identity/statistics and visual area; below this width the same slot becomes a background with a theme-aware scrim. Social counts remain visible and wrap.
- Preserve default NetEase, custom local image and user-authored HTML. Add optional simulated spectrum (16 transform-only bars), and existing cover-color PlayerBackground. Keep prior stored mode defaults.
- Visual activity depends on route, viewport intersection, document visibility, playback and reduced motion. HTML iframe unmounts offscreen or in reduced motion; its animation restarts when remounted. Existing sandbox retained without extra privileges; not a comprehensive review of Tauri IPC or external network access.
- Test 320/360/390/480/719/720/860px card widths, both themes, long names, missing counts, unavailable artwork, pause/loading, return from another route, reduced motion, and custom background modes. Actual visual/native validation is still required.

## Phase 2
- Own and public profile now share a semantic StatGrid; hero retains its own tonal treatment without a blur layer for each cell.
- Spectrum uses paused CSS animations, preserving phase instead of resetting when playback stops. Reduced motion still disables them entirely. Narrow-card scrim is slightly lighter for visibility; check contrast on real artwork.
- Browser regression: run the fixture dev server and scripts/browser/profile-card.mjs with PR9_PLAYWRIGHT_MODULE and ZT_BROWSER_URL (defaults to 5196). Checks widths, both themes, social/stat visibility, reduced motion, route/pause lifecycle and 58/42 split. Existing library appearance test points at the new card; other legacy sections may need a separate update. No new workflow/dependency.

## Phase 3
- Own and public profiles share ProfileAvatar and IdentityBadge; source URLs go through the existing cover helper and failed portraits fall back to the same icon. Responsive sizes remain owned by the parent layout. Long public nicknames wrap instead of forcing a single line.
- ConnectionChip distinguishes interactive service settings links from display-only status; text remains explicit regardless of color, with existing touch targets and focus treatment.
- Rendering regression now follows StatGrid delegation and checks actual dl/dt/dd semantics instead of requiring inline markup.

## Narrow-card refinement
- Below 720px, flatten identity, social counts, connections and statistics into one surface; allow the signature to span the full width, retain explicit connection status and 44px interactive targets. Keep the shared DOM and the existing 58:42 wide-card composition. Subdue the backdrop behind text without changing stored visual-mode preferences.
- Source guard and browser checks cover flat stat cells, full-width signature and minimum connection touch targets. Native visual acceptance remains separate.
