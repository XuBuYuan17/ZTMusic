# UI overlays — first pass
- Extract MobilePageBar to keep MobileApp under its existing 446-line budget; retain page chrome callbacks, title hiding, existing external layout and top actions.
- SheetHandle owns drag and click handling for MobileSheet, NestedActionSheet and PlayerMoreMenu. It remains a direct DOM child of its panel so mobileDrag moves the correct target. Child sheets retain their own back callback; no new top-level registration.
- MobileSheet Escape/system back use the same optional dismiss callback as backdrop, while explicit close/handle retain onClose. Existing focus stack, portal, transition and dismissal timing remain.
- ActionRow shares icon/label, disabled/danger/checked state, focus, and menu/dialog semantics in player and playlist menus. Existing playlist-specific edit icon and responsive CSS retained.
- Remaining song/queue/settings menu variants need further audit; no claim of full UI or native runtime validation. No dependency/workflow changes.
