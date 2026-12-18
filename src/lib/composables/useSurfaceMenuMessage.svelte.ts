import { onDestroy } from 'svelte'

// One feedback lifecycle for both player shells. The visual menus stay platform-specific.
export function useSurfaceMenuMessage() {
  let value = $state('')
  let timer: ReturnType<typeof setTimeout> | undefined

  function cancelTimer() {
    clearTimeout(timer)
    timer = undefined
  }

  function show(text: string) {
    cancelTimer()
    value = text
    timer = setTimeout(() => {
      timer = undefined
      if (value === text) value = ''
    }, 1600)
  }

  function clear() {
    cancelTimer()
    value = ''
  }

  // A secondary panel may own persistent status text until it is replaced.
  function setPersistent(text: string) {
    cancelTimer()
    value = text
  }

  onDestroy(cancelTimer)
  return { get value() { return value }, show, clear, setPersistent }
}
