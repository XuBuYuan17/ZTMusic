/** Focus a visible enabled menu action, preferring the action that opened a subview. */
export function focusVisibleMenuItem(menu: HTMLElement | null, preferredLabel: string | null = null): boolean {
  if (!menu?.isConnected) return false
  const items = [...menu.querySelectorAll<HTMLButtonElement>('button:not(:disabled)')]
    .filter(item => !item.disabled && item.getClientRects().length > 0 && !item.closest('[hidden], [inert]'))
  const preferred = preferredLabel
    ? items.find(item => item.classList.contains('am-more-item') && item.getAttribute('aria-label') === preferredLabel)
    : undefined
  const target = preferred ?? items[0]
  if (!target) return false
  target.focus({ preventScroll: true })
  return true
}
