/**
 * Layout mode self-check.
 * Run: node --experimental-strip-types src/lib/utils/layout-mode.test.ts
 * Status code: 0 = pass, 1 = fail.
 */

import { shouldUseMobileLayout } from './layout-mode.ts'

let passed = 0
let failed = 0

function assertEqual(actual: unknown, expected: unknown, msg: string) {
  if (actual === expected) {
    passed++
  } else {
    console.error(`FAIL: ${msg} — expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`)
    failed++
  }
}

const locationState = { search: '' }
globalThis.window = {
  location: locationState,
  matchMedia(query: string) {
    return { matches: query === '(pointer: coarse)' }
  },
} as unknown as Window & typeof globalThis

assertEqual(shouldUseMobileLayout(390, 844, 'auto'), true, 'auto uses mobile layout on phones')
Object.defineProperty(globalThis, 'navigator', { configurable: true, value: { userAgent: 'Android', maxTouchPoints: 5 } })
assertEqual(shouldUseMobileLayout(844, 390, 'auto'), false, 'landscape phones use pc layout now that orientation decides')
assertEqual(shouldUseMobileLayout(844, 390, 'pc'), false, 'pc override wins in landscape')
assertEqual(shouldUseMobileLayout(1440, 900, 'auto'), false, 'large landscape devices keep pc layout')
Object.defineProperty(globalThis, 'navigator', { configurable: true, value: { userAgent: 'desktop', maxTouchPoints: 0 } })
assertEqual(shouldUseMobileLayout(844, 390, 'auto'), false, 'desktop landscape keeps pc layout')
assertEqual(shouldUseMobileLayout(768, 1024, 'auto'), true, 'portrait tablets use mobile layout')
assertEqual(shouldUseMobileLayout(1024, 1024, 'auto'), true, 'square windows use mobile layout')
assertEqual(shouldUseMobileLayout(0, 0, 'auto'), false, 'unknown size falls back to pc layout')
assertEqual(shouldUseMobileLayout(390, 844, 'pc'), true, 'pc preference falls back to mobile when the desktop shell cannot fit')
assertEqual(shouldUseMobileLayout(1440, 900, 'pc'), false, 'pc preference stays pc on a wide window')
assertEqual(shouldUseMobileLayout(768, 1024, 'mobile'), true, 'mobile override wins in portrait')
assertEqual(shouldUseMobileLayout(1024, 768, 'mobile'), true, 'mobile override works in landscape')

// APK 容器：横屏也走手持端 —— 播放页/歌词页的横屏两栏布局只在 html.mobile-runtime 下生效
assertEqual(shouldUseMobileLayout(844, 390, 'auto', 'android'), true, 'the APK keeps the mobile shell in landscape')
assertEqual(shouldUseMobileLayout(1440, 900, 'pc', 'android'), false, 'the APK honors explicit PC preference')
assertEqual(shouldUseMobileLayout(844, 390, 'pc', 'android'), false, 'landscape APK can switch to PC')
assertEqual(shouldUseMobileLayout(390, 844, 'pc', 'android'), true, 'narrow APK viewport preserves the mobile fallback')
assertEqual(shouldUseMobileLayout(844, 390, 'mobile', 'android'), true, 'APK mobile override remains available')
assertEqual(shouldUseMobileLayout(844, 390, 'auto', 'other'), false, 'the desktop shell still switches by orientation')

assertEqual(shouldUseMobileLayout(844, 390, 'auto', 'ohos'), true, 'OHOS auto keeps handheld layout')
assertEqual(shouldUseMobileLayout(1440, 900, 'pc', 'ohos'), false, 'OHOS honors explicit PC mode')
assertEqual(shouldUseMobileLayout(390, 844, 'pc', 'ohos'), true, 'OHOS narrow viewport keeps mobile fallback')

// ?mobile 在两种方向都强制手持端布局
locationState.search = '?mobile'
assertEqual(shouldUseMobileLayout(844, 390, 'pc', 'android'), true, '?mobile overrides explicit Android PC mode')
assertEqual(shouldUseMobileLayout(900, 1440, 'pc'), true, '?mobile forces portrait mobile layout even with pc override')
assertEqual(shouldUseMobileLayout(1440, 900, 'pc'), true, '?mobile forces landscape mobile layout')
locationState.search = ''

console.log(`\nlayout-mode: ${passed} passed, ${failed} failed`)
process.exitCode = failed ? 1 : 0
