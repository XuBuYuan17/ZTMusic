/**
 * Hover reveal self-check.
 * Run: node src/lib/utils/hover-reveal.test.ts
 * Status code: 0 = pass, 1 = fail.
 */

import { createHoverReveal } from './hover-reveal.ts'

let failed = 0
function check(value: boolean, message: string): void {
  if (!value) {
    console.error(`FAIL: ${message}`)
    failed++
  }
}

const reveal = createHoverReveal(8)
check(!reveal.move(true, 100, 100), 'first move inside the zone only arms the gesture')
check(!reveal.move(true, 102, 101), 'tiny movement inside the zone does not reveal')
check(reveal.move(true, 112, 100), 'second move past the distance threshold reveals')

reveal.reset()
check(!reveal.move(true, 100, 100), 'reset requires arming again')
check(!reveal.move(false, 200, 200), 'leaving the zone does not reveal')
check(!reveal.move(true, 100, 100), 'leaving the zone resets the gesture')
check(reveal.move(true, 109, 100), 'a fresh deliberate move after leaving reveals')

if (failed) process.exitCode = 1
else console.log('hover-reveal self-check passed')
