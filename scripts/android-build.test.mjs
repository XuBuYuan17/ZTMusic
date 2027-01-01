import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { runInNewContext } from 'node:vm'

const read = path => readFile(new URL(`../${path}`, import.meta.url), 'utf8')
const [workflow, cargo, lib, stableText, devText, ignore, androidText, mobileHtml, mobileVite] = await Promise.all([
  read('.github/workflows/build.yml').then(text => text.replace(/\r\n/g, '\n')),
  read('src-tauri/Cargo.toml'), read('src-tauri/src/lib.rs'),
  read('src-tauri/tauri.conf.json'), read('src-tauri/tauri.dev.conf.json'), read('.gitignore'),
  read('src-tauri/tauri.android.conf.json'), read('apps/mobile/index.html'), read('apps/mobile/vite.config.mjs'),
])

const triggers = workflow.match(/^on:\r?\n([\s\S]*?)^permissions:/m)?.[1]
assert.ok(triggers)
const androidJob = workflow.slice(workflow.indexOf('\n  android:\n'), workflow.indexOf('\n  release:\n'))
assert.match(androidJob, /if: github\.event_name == 'workflow_dispatch' && startsWith\(github\.ref, 'refs\/heads\/'\) && inputs\.build_android == true/, 'test APK builds must be manually triggered on branches only')
assert.match(androidJob, /needs: source-check/, 'Android builds reuse the shared source check')
assert.match(triggers, /options: \[debug, release\]/, 'both debug and optimized release must be selectable')
assert.match(triggers, /default: debug/, 'existing test builds keep their default')
assert.match(workflow, /permissions:\r?\n  contents: read/, 'Android packaging does not need release permissions')
assert.ok(!/action-gh-release|gh release|pull_request_target/.test(androidJob), 'test builds must not publish or run on untrusted triggers')
assert.match(androidJob, /cancel-in-progress: false/, 'test signing-key initialization is serialized')

const config = JSON.parse(workflow.match(/^  ANDROID_CONFIG: '(.+)'$/m)?.[1] ?? '{}')
assert.equal(config.identifier, 'com.zheting.music.androidtest')
assert.notEqual(config.identifier, JSON.parse(stableText).identifier, 'test data must not overwrite a stable installation')
assert.notEqual(config.identifier, JSON.parse(devText).identifier, 'Android tests use their own identity')
assert.deepEqual(Object.keys(config).sort(), ['identifier', 'productName'], 'CI overrides only the test identity so the Android platform config stays in charge of the frontend build')
const androidConfig = JSON.parse(androidText)
assert.equal(androidConfig.build?.frontendDist, '../apps/mobile/dist', 'Android bundles the standalone mobile app instead of the desktop dist')
assert.equal(androidConfig.build?.beforeBuildCommand, 'pnpm build:mobile', 'Android packaging runs the mobile Vite build')
assert.equal(androidConfig.build?.devUrl, 'http://localhost:5178', 'Android development points at the mobile dev server')
assert.equal(androidConfig.build?.beforeDevCommand, 'pnpm dev:mobile', 'Android development starts the mobile dev server')
assert.equal(androidConfig.productName, undefined, 'Android platform config must not override the product name')
assert.equal(androidConfig.identifier, undefined, 'Android platform config must not override the package identity')
assert.match(mobileHtml, /data-app="mobile"/, 'Android frontend entry carries the standalone mobile marker')
assert.match(mobileVite, /outDir:\s*`\$\{mobileRoot\}dist`/, 'mobile Vite output matches the Android frontendDist')
assert.match(workflow, /android init[^\r\n]*--config "\$ANDROID_CONFIG"/, 'init must use the test package identity')
assert.match(workflow, /args=\(--ci --apk --target aarch64 --config "\$ANDROID_CONFIG"\)/, 'both modes build arm64 with the same package identity')
assert.match(workflow, /pnpm tauri android build "\$\{args\[@\]\}"/, 'preserve arguments including configuration JSON as one argument')
assert.match(workflow, /android init --ci --skip-targets-install/, 'CI must not prompt or install additional Rust targets')
assert.match(workflow, /targets: aarch64-linux-android/, 'the selected Rust target must already be installed')
assert.match(workflow, /if \[\[ "\$\{\{ inputs.build_type \}\}" == "debug" \]\]; then args\+=\(--debug\); fi/, 'only debug adds --debug; release uses Cargo optimizations')
assert.match(workflow, /inputs.build_type == 'release' && 'stable' \|\| 'dev'/, 'optimized builds disable the frontend developer channel')
assert.match(androidJob, /name: Build test APK[\s\S]*?CARGO_PROFILE_DEV_DEBUG: '0'[\s\S]*?pnpm tauri android build/, 'debug APKs omit Rust debug information without changing the debug channel')
assert.match(androidJob, /name: Verify mobile frontend bundle[\s\S]*?test -f apps\/mobile\/dist\/index\.html[\s\S]*?grep -q 'data-app="mobile"' apps\/mobile\/dist\/index\.html/, 'CI must verify the Android build produced the standalone mobile bundle')
assert.match(workflow, /pnpm install --frozen-lockfile/, 'use the repository dependency lock')
assert.match(workflow, /uses: android-actions\/setup-android@v3\r?\n        with:\r?\n          packages: platform-tools\r?\n/, 'SDK setup must override the obsolete tools package default')
assert.match(workflow, /apksigner" verify --verbose/, 'reject an unsigned or invalid APK')
assert.match(workflow, /name: Test Android native plugin[\s\S]*?\.\/gradlew testDebugUnitTest/, 'native plugin unit tests must run in remote CI')
assert.match(workflow, /if-no-files-found: error/, 'missing output must fail the build')
assert.match(workflow, /path: src-tauri\/gen\/android\/app\/build\/outputs\/apk\/\*\*\/\*\.apk/, 'upload APKs only, excluding keystores and generated source')
assert.ok(!/path: ~\/\.android\/debug\.keystore/.test(workflow), 'private keys must not be stored in Actions cache')
assert.match(workflow, /secrets\.ANDROID_TEST_KEYSTORE_BASE64/)
assert.match(workflow, /secrets\.ANDROID_TEST_KEYSTORE_PASSWORD/)
assert.match(workflow, /apksigner" sign[\s\S]*?--ks-key-alias zheting-test[\s\S]*?--out "\$apk\.signed" "\$apk"/, 'both modes must use the persistent test key')
assert.match(workflow, /trap 'rm -f "\$keystore"' EXIT/, 'the temporary key is removed after signing')
assert.match(workflow, /android-aarch64-\$\{\{ inputs.build_type \}\}/, 'debug and release Rust caches stay separate')
assert.match(workflow, /zheting-android-arm64-\$\{\{ inputs.build_type \}\}/, 'artifact names identify the selected mode')

const signing = workflow.match(/node --input-type=module <<'NODE'\r?\n([\s\S]*?)\r?\n          NODE/)?.[1]
assert.ok(signing, 'release signing setup must exist')
const signingCode = signing.replace(/^\s*import[^\r\n]*\r?\n/gm, '')
const generated = 'buildTypes {\n    getByName("debug") { isDebuggable = true }\n    getByName("release") {\n        isMinifyEnabled = true\n    }\n}\n'
let signed
runInNewContext(signingCode, {
  readFileSync: () => generated,
  writeFileSync(path, content) { assert.equal(path, 'src-tauri/gen/android/app/build.gradle.kts'); signed = content },
})
assert.ok(signed.includes('getByName("release") {\n            signingConfig = signingConfigs.getByName("debug")'), 'release uses the cached test certificate')
assert.ok(signed.includes('getByName("debug") { isDebuggable = true }'), 'debug settings remain intact')
assert.ok(signed.includes('isMinifyEnabled = true'), 'generated release optimizations remain intact')
assert.throws(() => runInNewContext(signingCode, { readFileSync: () => '', writeFileSync() { assert.fail('unsupported template must not be modified') } }), /release build type not found/, 'unexpected templates fail instead of producing an unsigned APK')

const library = cargo.match(/\[lib\]([\s\S]*?)\[features\]/)?.[1] ?? ''
for (const kind of ['staticlib', 'cdylib', 'rlib']) assert.ok(library.includes(`"${kind}"`), `${kind} output is required`)
const dependencies = cargo.match(/\[dependencies\]([\s\S]*?)\[target\./)?.[1] ?? ''
assert.ok(!/tauri-plugin-(?:single-instance|window-state)/.test(dependencies), 'mobile must not compile desktop-only plugins')
assert.match(cargo, /\[target\.'cfg\(not\(any\(target_os = "android", target_os = "ios"\)\)\)'\.dependencies\]\r?\n(?:tauri-plugin-[^\r\n]+\r?\n){2}/, 'desktop plugins remain available on desktop targets')
assert.match(lib, /#\[cfg_attr\(mobile, tauri::mobile_entry_point\)\]\r?\npub fn run\(\)/, 'Android needs the Tauri mobile entry point')
assert.ok(ignore.includes('src-tauri/gen/'), 'generated Android projects stay out of Git')
assert.ok(ignore.includes('*.keystore') && ignore.includes('*.jks'), 'local signing keys stay out of Git')
assert.ok(!workflow.slice(workflow.indexOf('\n  release:\n')).includes('artifacts/**/*.apk'), 'test APKs must not enter the desktop release pipeline')
console.log('Android build checks passed: trigger, identity, signing, artifacts and mobile entry boundaries')
