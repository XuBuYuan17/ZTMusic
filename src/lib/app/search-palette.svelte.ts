let isOpen = $state(false)

export const searchPalette = {
  get open() { return isOpen },
  show(): void { isOpen = true },
  close(): void { isOpen = false },
  toggle(): void { isOpen = !isOpen },
}
