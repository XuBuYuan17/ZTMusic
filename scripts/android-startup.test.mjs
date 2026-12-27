import assert from 'node:assert/strict'
import { readFile, mkdtemp, mkdir, writeFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { execFileSync } from 'node:child_process'
import { stripTypeScriptTypes } from 'node:module'
import { runInNewContext } from 'node:vm'
import { fileURLToPath } from 'node:url'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const source = await read('src/lib/app/android-startup.ts')
const script = stripTypeScriptTypes(source.replace(/^import .*\r?\n/gm, '').replace(/^export /gm, ''))

for (const native of [false, true]) {
  for (const saved of [null, 'light', 'dark']) {
    const calls = []
    const removed = []
    const root = { dataset: {}, style: {}, classList: { remove: (...names) => removed.push(...names) } }
    const body = { style: {} }
    const context = {
      // 首帧标记用 rAF 链推迟解除启动期 class；测试里同步执行即可断言结果。
      requestAnimationFrame: callback => callback(),
      isTauriRuntime: () => native,
      runtimePlatform: () => native ? 'Android' : 'Windows',
      // android-startup 现在复用 runtime.ts 的 isAndroidRuntime()（组合逻辑由 runtime.test.ts 覆盖）
      isAndroidRuntime: () => native,
      matchMedia: query => ({ matches: query.includes('dark') }),
      localStorage: { getItem: () => saved },
      performance: { mark() {} },
      invoke: (...args) => { calls.push(args); return Promise.resolve() },
      document: {
        documentElement: root,
        body,
        querySelector: () => ({ setAttribute() {} }),
      },
    }
    runInNewContext(script, context)
    context.prepareAndroidStartup()
    assert.equal(context.useLightStatusIcons('dark', true, false), true, 'dark pages use light status icons')
    assert.equal(context.useLightStatusIcons('light', true, false), false, 'light pages use dark status icons')
    assert.equal(context.useLightStatusIcons('light', true, true), true, 'the fullscreen player uses light status icons')
    assert.equal(context.useLightStatusIcons('light', false, false), false, 'desktop layout does not force light icons')
    const expected = saved || 'dark'
    assert.equal(root.dataset.theme, expected)
    assert.equal(root.style.colorScheme, expected)
    assert.equal(body.style.backgroundColor, expected === 'dark' ? '#111113' : '#ffffff')
    assert.equal(calls.length, 0, 'startup theme application must never wait on or invoke native IPC')

    context.announceAndroidFrame()
    context.announceAndroidFrame()
    assert.equal(calls.length, native ? 1 : 0, 'mounted shell notifies Android exactly once')
    assert.deepEqual(removed, native ? ['android-startup-pending'] : [], '首帧后必须解除启动期 class，否则壁纸与过渡永久失效')
    if (native) {
      assert.equal(calls[0][1].payload.action, 'startupReady')
      context.syncAndroidTheme('light')
      assert.equal(calls.at(-1)[1].payload.action, 'appTheme')
      context.syncAndroidTheme('light', true)
      assert.equal(calls.at(-1)[1].payload.data.lightStatusIcons, true, 'immersive surfaces request light status icons')
    }
  }
}

const playerSource = await read('src/lib/stores/player.svelte.ts')
const initialStateBody = playerSource.match(/_restoreInitialState\(\): void \{([\s\S]*?)\n  \}/)?.[1]
assert.ok(initialStateBody)
for (const native of [true, false]) {
  const largeReads = []
  const stateContext = {
    engine: { native, setVolume() {} },
    STORAGE_KEYS: new Proxy({}, { get: (_, key) => key }),
    getSetting: (_, fallback) => fallback,
    getBooleanSetting: (_, fallback) => fallback,
    readPersistedSession: ({ includeQueue = true } = {}) => {
      if (includeQueue) largeReads.push('queue')
      return { trackId: 0, queue: [], queueIndex: -1, shuffleState: null, time: 0, title: '', artist: '', cover: '', duration: 0 }
    },
    restoreShuffleState: () => null,
  }
  runInNewContext(stripTypeScriptTypes('function restore() {' + initialStateBody + '}'), stateContext)
  stateContext.restore.call({})
  assert.equal(largeReads.length, native ? 0 : 1, 'Android must not parse the redundant large WebView queue')
}

const main = await read('src/main.js')
assert.match(main, /prepareAndroidStartup\(\)/)
assert.doesNotMatch(main, /await prepareAndroidStartup\(\)/, 'App mount must not wait for startup preparation')
assert.doesNotMatch(main, /installAndroidStartup/, 'no JS reveal/splash coordinator remains')

const app = await read('src/App.svelte')
assert.doesNotMatch(app, /StartupSplash|startupActive|startupShellReady|ztmusic:android-reveal|ztmusic:system-splash-exit/)
assert.match(app, /\$effect\(\(\) => \{ untrack\(\(\) => player\.restore\(\)\) \}\)/, 'playback hydration runs in parallel with first paint')
assert.match(app, /if \(isMobileRuntime\(\)\) void loadMobileApp\(\)/, 'mobile shell chunk starts loading as soon as App evaluates')

const activity = await read('src-tauri/android/MainActivity.kt')
assert.ok(activity.indexOf('installSplashScreen()') < activity.indexOf('super.onCreate(savedInstanceState)'))
assert.match(activity, /isAppearanceLightStatusBars\s*=\s*!\(lightStatusIcons\s*\?:\s*\(currentTheme\s*==\s*"dark"\)\)/, 'status bar icons follow the requested appearance with a theme fallback')
assert.match(activity, /setKeepOnScreenCondition \{ !uiFrameSubmitted \}/)
assert.match(activity, /setOnExitAnimationListener \{ provider -> provider\.remove\(\) \}/)
assert.ok(!/postVisualStateCallback|ViewTreeObserver|FastOutSlowInInterpolator|ValueAnimator/.test(activity), 'custom first-frame/exit animation machinery is removed')
assert.ok(!/view\.alpha\s*=\s*0f|scaleX\(|scaleY\(|ztmusic:android-reveal/.test(activity), 'WebView is never hidden for a branded reveal')
assert.ok(!/320L|8000L/.test(activity), 'no artificial startup minimum or legacy reveal watchdog remains')
assert.match(activity, /3000L/, 'failure watchdog releases the static system launch surface')
assert.ok(!/overridePendingTransition|windowEnterAnimation|Thread\.sleep|startActivity\(/.test(activity))
assert.match(activity, /preferredDisplayModeId\s*=\s*bestMode\.modeId/, 'Android unlocks the highest supported refresh mode')
assert.match(activity, /preferredRefreshRate\s*=\s*bestMode\.refreshRate/)
assert.match(activity, /supportedModes/, 'refresh mode discovery uses Display.supportedModes')
assert.match(activity, /Build\.VERSION_CODES\.R/, 'new display API is guarded for older Android versions')
assert.match(activity, /it\.physicalWidth\s*==\s*currentMode\.physicalWidth\s*&&\s*it\.physicalHeight\s*==\s*currentMode\.physicalHeight/, 'never switch away from the native resolution')
assert.match(activity, /sameResolutionModes\.maxByOrNull\s*\{\s*it\.refreshRate\s*\}/, 'pick the highest refresh rate within the same resolution')
assert.match(activity, /Manifest\.permission\.POST_NOTIFICATIONS/, 'Android 13+ notification permission is requested')
assert.match(activity, /ActivityCompat\.requestPermissions\(this, arrayOf\(permission\)/, 'runtime request is issued from MainActivity')
assert.match(activity, /Build\.VERSION_CODES\.TIRAMISU/, 'notification permission request is API 33+ gated')

for (const [directory, color] of [['values', '#ffffff'], ['values-night', '#111113']]) {
  const xml = await read('src-tauri/android/res/' + directory + '/zt_startup.xml')
  assert.ok(xml.includes(color))
  assert.match(xml, /windowSplashScreenAnimatedIcon">@drawable\/zt_startup_empty/)
  assert.match(xml, /windowSplashScreenIconBackgroundColor">@android:color\/transparent/)
  assert.match(xml, /postSplashScreenTheme">@style\/Theme.ZTMusic/)
}
const adaptive = await read('src-tauri/android/res/mipmap-anydpi-v26/ic_launcher.xml')
assert.match(adaptive, /<adaptive-icon[\s\S]*<background[\s\S]*<foreground/)
const foreground = await read('src-tauri/android/res/drawable/zt_launcher_foreground.xml')
// The generated foreground already includes the adaptive safe-zone padding.
// A second XML inset would shrink the artwork again; icon-audit.py verifies the pixel contour.
assert.match(foreground, /<inset[\s\S]*android:inset="0%"/, 'do not double-inset the generated safe-zone foreground')
assert.match(foreground, /android:src="@drawable\/zt_portrait"/)
assert.doesNotMatch(foreground, /android:(width|height)="80dp"/)
assert.ok(!activity.includes('SplashActivity'))
const emptyIcon = await read('src-tauri/android/res/drawable/zt_startup_empty.xml')
assert.match(emptyIcon, /android:fillColor="@android:color\/transparent"/)
assert.ok(!/bitmap|zt_portrait|ic_launcher/.test(emptyIcon), 'system startup drawable must stay visually empty')

// Exercise the actual Android overlay generator against a regenerated project, including a second run.
const project = await mkdtemp(join(tmpdir(), 'zt-startup-'))
try {
  await mkdir(join(project, 'app/src/main'), { recursive: true })
  await writeFile(join(project, 'app/build.gradle.kts'), 'android { namespace = "com.zheting.music.androidtest" }\ndependencies { }\n')
  const alias = '<activity-alias android:name=".MainActivity" android:targetActivity=".Other" android:label="alias"><intent-filter /></activity-alias>'
  const otherActivity = '<activity android:name=".Other" android:label="other"><intent-filter /></activity>'
  const mainActivity = '<activity\n                android:name=".MainActivity"\n                android:exported="true"\n                android:label="preserved"><intent-filter /></activity>'
  await writeFile(join(project, 'app/src/main/AndroidManifest.xml'),
    `<manifest><application>${alias}${otherActivity}${mainActivity}</application></manifest>`)
  const generator = new URL('./configure-android-startup.mjs', import.meta.url)
  execFileSync(process.execPath, [fileURLToPath(generator), project])
  const firstManifest = await readFile(join(project, 'app/src/main/AndroidManifest.xml'), 'utf8')
  execFileSync(process.execPath, [fileURLToPath(generator), project])
  const gradle = await readFile(join(project, 'app/build.gradle.kts'), 'utf8')
  const manifest = await readFile(join(project, 'app/src/main/AndroidManifest.xml'), 'utf8')
  assert.equal(manifest, firstManifest, 're-running the generator must leave the manifest unchanged')
  assert.equal(gradle.match(/core-splashscreen/g).length, 1)
  assert.equal(manifest.match(/Theme.ZTMusic.Starting/g).length, 1)
  assert.equal(manifest.match(/android:windowSoftInputMode\s*=/g).length, 1)
  assert.match(manifest, /android:windowSoftInputMode="adjustResize"/)
  assert.match(manifest, /<application\b[^>]*android:hardwareAccelerated="true"/s, 'application enables hardware acceleration')
  assert.equal(manifest.match(/android:hardwareAccelerated\s*=/g).length, 2, 'application and MainActivity both enable hardware acceleration')
  assert.match(manifest, /android:label="preserved"/, 'preserve unrelated Activity attributes')
  assert.ok(manifest.includes(alias), 'do not mistake an activity-alias for MainActivity')
  assert.ok(manifest.includes(otherActivity), 'do not modify other Activity elements')
  assert.equal((manifest.match(/<activity(?=\s|>)/g) || []).length, 2)
  assert.equal((manifest.match(/<activity-alias(?=\s|>)/g) || []).length, 1)
  assert.equal(manifest.match(/android\.permission\.CAMERA/g).length, 1, 'the optional pairing camera permission is declared once')
  assert.match(manifest, /android\.hardware\.camera" android:required="false"/)

  const generatedMain = (manifest.match(/<activity(?=\s|>)[^>]*>/gs) || [])
    .find(activity => /\bandroid:name\s*=\s*(["'])\.MainActivity\1/.test(activity))
  assert.ok(generatedMain)
  const singleQuotedMain = generatedMain
    .replace('android:name=".MainActivity"', "android:name = '.MainActivity'")
    .replace('android:label="preserved"', () => "android:label = 'preserved-$&'")
    .replace('android:theme="@style/Theme.ZTMusic.Starting"', "android:theme = '@style/Existing'")
    .replace('android:windowSoftInputMode="adjustResize"', "android:windowSoftInputMode = 'stateHidden | adjustPan'")
    .replace('android:hardwareAccelerated="true"', "android:hardwareAccelerated = 'false'")
  const generatedApp = manifest.match(/<application\b[^>]*>/s)[0]
  const singleQuotedApp = generatedApp.replace(
    'android:hardwareAccelerated="true"',
    "android:hardwareAccelerated = 'false'",
  )
  await writeFile(
    join(project, 'app/src/main/AndroidManifest.xml'),
    manifest.replace(generatedMain, () => singleQuotedMain).replace(generatedApp, () => singleQuotedApp),
  )
  execFileSync(process.execPath, [fileURLToPath(generator), project])
  const normalizedManifest = await readFile(join(project, 'app/src/main/AndroidManifest.xml'), 'utf8')
  execFileSync(process.execPath, [fileURLToPath(generator), project])
  const updatedManifest = await readFile(join(project, 'app/src/main/AndroidManifest.xml'), 'utf8')
  assert.equal(updatedManifest, normalizedManifest, 're-running with a pre-existing mode must be idempotent')
  const updatedMainActivities = (updatedManifest.match(/<activity(?=\s|>)[^>]*>/gs) || [])
    .filter(activity => /\bandroid:name\s*=\s*(["'])\.MainActivity\1/.test(activity))
  assert.equal(updatedMainActivities.length, 1, 'select the MainActivity rather than the similarly named alias')
  assert.equal(updatedManifest.match(/android:theme\s*=/g).length, 1, 'replace, rather than duplicate, a single-quoted theme')
  assert.equal(updatedManifest.match(/android:windowSoftInputMode\s*=/g).length, 1)
  assert.match(updatedManifest, /android:windowSoftInputMode="stateHidden\|adjustResize"/, 'trim state flags and replace the adjust mode')
  assert.equal(updatedManifest.match(/android:hardwareAccelerated\s*=/g).length, 2, 're-running never duplicates the acceleration flag')
  assert.match(updatedManifest, /<application\b[^>]*android:hardwareAccelerated="true"/s, 'application hardware acceleration is normalized to true')
  assert.match(updatedManifest, /android:hardwareAccelerated="true"/, 'launcher hardware acceleration is normalized to true')
  assert.match(updatedManifest, /android:label\s*=\s*'preserved-\$&'/, 'preserve replacement-string tokens in unrelated attributes')
  assert.ok(updatedManifest.includes(alias), 'leave an earlier activity-alias unchanged')
  assert.ok(updatedManifest.includes(otherActivity), 'leave an earlier Activity unchanged')

  const generatedMainActivity = await readFile(join(project, 'app/src/main/java/com/zheting/music/androidtest/MainActivity.kt'), 'utf8')
  assert.ok(generatedMainActivity.startsWith('package com.zheting.music.androidtest'))
  assert.ok(!generatedMainActivity.includes('__PACKAGE__'))
  const bytes = await readFile(join(project, 'app/src/main/res/drawable/zt_portrait.png'))
  const original = await readFile(new URL('../src-tauri/icons/android-foreground.png', import.meta.url))
  assert.ok(bytes.equals(original), 'copy the generated adaptive foreground unchanged')
  assert.equal(await readFile(join(project, 'app/src/main/res/drawable/zt_launcher_foreground.xml'), 'utf8'), foreground, 'copy the safe-zone foreground on every build')
  assert.equal(await readFile(join(project, 'app/src/main/res/drawable/zt_startup_empty.xml'), 'utf8'), emptyIcon, 'generator must copy the transparent system startup drawable')
} finally {
  await rm(project, { recursive: true, force: true })
}
console.log('Android startup: synchronous theme, immediate shell handoff, parallel restore and static system launch surface passed')
