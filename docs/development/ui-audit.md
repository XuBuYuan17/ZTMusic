# ZT UI audit / phase 1
Baseline: integration/ui-performance, 2103949. Preserve current theme colors, accent customization, typography, safe areas, queue and audio logic. Do not replace entire UI or add libraries.

## Verified inventory
- app.css already defines color, radius, duration, easing and layer tokens. Extend rather than recreate design system.
- SongMoreButton, PCPlayer and PlayerMoreMenu had independent more-button markup and differing icon direction/size/feedback. Migrate to one MoreButton; retain existing external layout classes and bound desktop menu anchor.
- BackButton already shared by page shells; PC lyric capsule duplicated it. Add a capsule variant to preserve its existing hover/reveal and position.
- MobileSheet and NestedActionSheet already share focus, drag and transitions. Do not duplicate or replace them.
- SongContextMenu and PlayerMoreMenu menu row sizes differ by role; introduce common desktop/touch density and interaction tokens without collapsing desktop popover vs mobile sheet.
- CSS has multiple late mobile/desktop override layers; avoid broad global selector replacements in first pass.

## Next
Audit every remaining inline action/duplicate header and menu, shared error/loading/empty states; reconcile motion controllers and responsive layout. Measure actual compositor layers and frame time on Android and Windows before removing blur or rewriting morph animations. Verify screenshot/keyboard/focus/anchor behavior at narrow PC, desktop, mobile widths and reduced motion.
