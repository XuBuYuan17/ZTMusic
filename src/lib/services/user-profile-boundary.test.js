import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const api = await readFile(new URL('../api/client.ts', import.meta.url), 'utf8')
const router = await readFile(new URL('../stores/router.svelte.ts', import.meta.url), 'utf8')
const desktopHost = await readFile(new URL('../components/layout/DesktopPageHost.svelte', import.meta.url), 'utf8')
const mobileApp = await readFile(new URL('../../../apps/mobile/src/components/MobileApp.svelte', import.meta.url), 'utf8')

assert.match(api, /userFollow\(id:[\s\S]*request\('\/follow',[\s\S]*cache: false/, 'follow mutation must use the uncached /follow endpoint')
assert.doesNotMatch(router, /function goUser\(|view === 'user'|prev\.view === 'user'/, 'removed user profile route must not remain in the router')
assert.doesNotMatch(desktopHost, /UserProfilePage|loadUserProfilePage|view === 'user'/, 'desktop host must not render a user profile route')
assert.doesNotMatch(mobileApp, /UserProfilePage|page\.view === 'user'|onOpenUser/, 'mobile shell must not render a user profile route')
assert.match(mobileApp, /const primaryViews = \['explore', 'search', 'library', 'settings'\]/, 'primary mobile views stay unchanged')
assert.doesNotMatch(api, /request\('\/follow',[\s\S]*cache: true/, 'follow mutation stays uncached')

console.log('user profile boundary: removed route guarded, 6 assertions passed')
