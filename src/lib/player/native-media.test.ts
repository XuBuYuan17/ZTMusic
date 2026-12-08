import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { selectMediaBackend } from './native-media-platform.ts'

assert.equal(selectMediaBackend(false, 'Win32'), 'web', 'browser build should use Media Session')
assert.equal(selectMediaBackend(true, 'Win32'), 'native', 'Tauri Windows should use native SMTC')
assert.equal(selectMediaBackend(true, 'Linux x86_64'), 'native', 'Tauri Linux should use MPRIS')
assert.equal(selectMediaBackend(true, 'MacIntel'), 'web', 'Tauri macOS should keep Media Session')
assert.equal(selectMediaBackend(true, 'Linux aarch64 Android'), 'android', 'Android must use its own service, not Web Media Session or Linux MPRIS')

assert.equal(selectMediaBackend(true, 'Linux aarch64 OpenHarmony'), 'web', 'OHOS must not use Linux MPRIS')
assert.equal(selectMediaBackend(true, 'Linux Android HarmonyOS'), 'web', 'OHOS must not use Android Media3')

const root = new URL('../../../', import.meta.url)
const smtc = await readFile(new URL('src-tauri/src/windows_smtc.rs', root), 'utf8')
const tauriLib = await readFile(new URL('src-tauri/src/lib.rs', root), 'utf8')
const player = await readFile(new URL('src/lib/stores/player.svelte.ts', root), 'utf8')
const config = JSON.parse(await readFile(new URL('src-tauri/tauri.conf.json', root), 'utf8')) as {
  app: { windows: Array<{ additionalBrowserArgs?: string }> }
}

assert.ok(smtc.includes('GetForWindow'), 'Windows SMTC must bind to the Tauri HWND')
assert.ok(smtc.includes('SetCurrentProcessExplicitAppUserModelID'), 'Windows process must register an AUMID')
assert.ok(!smtc.includes('MediaPlayer::new()'), 'do not recreate the empty automatic MediaPlayer session')
assert.ok(
  tauriLib.indexOf('WindowsSmtcState::new') > tauriLib.indexOf('pub fn run()'),
  'Windows SMTC must initialize in the main app setup after the configured window exists',
)
assert.ok(player.includes('shouldUseWebMediaSession() &&'), 'player metadata must be gated away from WebView2 on Windows')
assert.ok(player.includes('navigator.mediaSession.metadata = new MediaMetadata'), 'web builds must publish Media Session metadata')
assert.ok(player.includes("this._setMediaActionHandler('nexttrack'"), 'web builds must expose Media Session controls')
assert.match(
  config.app.windows[0]?.additionalBrowserArgs ?? '',
  /HardwareMediaKeyHandling/,
  'WebView2 hardware media handling must stay disabled',
)

const nativeMedia = await readFile(new URL('src/lib/player/native-media.ts', root), 'utf8')
const sync = nativeMedia.slice(nativeMedia.indexOf('export function syncNativeMedia()'), nativeMedia.indexOf('function _doSyncNative()'))
assert.ok(sync.indexOf('if (!_tauriInvoke || !shouldUseNativeBridge()) return') >= 0)
assert.ok(sync.indexOf('if (!_tauriInvoke || !shouldUseNativeBridge()) return') < sync.indexOf('_getMetadata()'), 'non-native backends skip metadata allocation')
assert.ok(nativeMedia.indexOf("if (!shouldUseNativeBridge() || typeof window === 'undefined') return") < nativeMedia.indexOf("await import('@tauri-apps/api/core')"), 'only the desktop native backend initializes the bridge')
console.log('native media backend self-check passed')
