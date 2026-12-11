import assert from 'node:assert/strict'
import { focusVisibleMenuItem } from './menu-focus.ts'

type MockButton = {
  label: string
  element: HTMLButtonElement
}
const focused: string[] = []
function button(label: string, { action = true, visible = true, disabled = false, inert = false } = {}): MockButton {
  return {
    label,
    element: {
      disabled,
      getClientRects: () => visible ? [{ width: 30, height: 30 }] : [],
      closest: () => inert ? {} : null,
      classList: { contains: (value: string) => action && value === 'am-more-item' },
      getAttribute: (value: string) => value === 'aria-label' ? label : null,
      focus: (options: FocusOptions) => { assert.equal(options.preventScroll, true); focused.push(label) },
    } as unknown as HTMLButtonElement,
  }
}
function menu(items: MockButton[], connected = true): HTMLElement {
  return {
    isConnected: connected,
    querySelectorAll: () => items.map(item => item.element),
  } as unknown as HTMLElement
}

const open = button('取消收藏')
const hidden = button('添加到歌单', { visible: false })
const add = button('添加到歌单')
const close = button('返回', { action: false })
const disabled = button('音源与词源', { disabled: true })
const inert = button('播放器主题', { inert: true })

assert.equal(focusVisibleMenuItem(menu([open, add]), '添加到歌单'), true)
assert.equal(focused.at(-1), '添加到歌单', 'return selects the originating menu action')
assert.equal(focusVisibleMenuItem(menu([open, hidden]), '添加到歌单'), true)
assert.equal(focused.at(-1), '取消收藏', 'hidden preferred items fall back to a visible one')
assert.equal(focusVisibleMenuItem(menu([close, add]), '添加到歌单'), true)
assert.equal(focused.at(-1), '添加到歌单', 'the preferred action is selected, not the first back button')
assert.equal(focusVisibleMenuItem(menu([disabled, inert, add])), true)
assert.equal(focused.at(-1), '添加到歌单', 'disabled and inert actions are skipped')
const count = focused.length
assert.equal(focusVisibleMenuItem(menu([hidden, disabled, inert])), false)
assert.equal(focusVisibleMenuItem(menu([add], false), '添加到歌单'), false)
assert.equal(focusVisibleMenuItem(null), false)
assert.equal(focused.length, count, 'no focus escapes a closed or fully hidden menu')

console.log('Player menu focus: originating action, visibility, inert state and stale DOM checks passed')
