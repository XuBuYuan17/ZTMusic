import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { selectBuildContext } from './build-channel.mjs'
import { validateReleaseTag } from './validate-release-tag.mjs'

const workflow = await readFile(new URL('../.github/workflows/build.yml', import.meta.url), 'utf8')
const releasePrepare = await readFile(new URL('../.github/workflows/release-prepare.yml', import.meta.url), 'utf8')
const releasePublish = releasePrepare
const packageJson = JSON.parse(await readFile(new URL('../package.json', import.meta.url), 'utf8'))
const stable = JSON.parse(await readFile(new URL('../src-tauri/tauri.conf.json', import.meta.url), 'utf8'))
const dev = JSON.parse(await readFile(new URL('../src-tauri/tauri.dev.conf.json', import.meta.url), 'utf8'))

assert.ok(workflow.includes('build_windows:'), 'workflow_dispatch should expose the Windows build switch')
assert.ok(workflow.includes('build_linux:'), 'workflow_dispatch should expose the Linux build switch')
assert.match(workflow, /build_windows:[\s\S]*?default: false/, 'Windows packaging must be opt-in by default')
assert.match(workflow, /build_linux:[\s\S]*?default: false/, 'Linux packaging must be opt-in by default')
assert.ok(workflow.includes('needs: [source-check, windows, linux]'), 'release should wait for validation and both desktop builds')
assert.ok(workflow.includes('artifacts/**/*.exe'), 'tag releases should include Windows installers')
assert.ok(workflow.includes('artifacts/**/*.deb'), 'tag releases should include Debian packages')
assert.ok(workflow.includes('artifacts/**/*.rpm'), 'tag releases should include RPM packages')
assert.match(workflow, /build_android:[\s\S]*?default: false/, 'Android test builds must be opt-in')
assert.match(workflow, /android:\s*\n\s*name: Android arm64 test APK\s*\n\s*needs: source-check\s*\n\s*if: github\.event_name == 'workflow_dispatch' && startsWith\(github\.ref, 'refs\/heads\/'\) && inputs\.build_android == true/, 'Android builds only run by explicit branch dispatch after source checks')
assert.ok(!workflow.includes('artifacts/**/*.apk'), 'releases should not publish APK files')
assert.equal(packageJson.scripts['tauri:build:android'], undefined, 'package scripts should not expose Android builds')
assert.equal(packageJson.scripts['setup:android-signing'], undefined, 'package scripts should not expose Android signing')
assert.ok(!releasePrepare.includes('gh workflow run build.yml'), 'release prepare should not manually dispatch duplicate installer builds')
assert.ok(releasePrepare.includes('gh pr create --base main'), 'version updates must enter main through a PR')
assert.ok(!releasePrepare.includes('HEAD:main'), 'release preparation must not bypass main protection')
assert.ok(releasePrepare.includes("if: github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main'"), 'version preparation is restricted to explicit main dispatch')
assert.ok(releasePublish.includes('types: [closed]'), 'tagging must wait for a closed release PR')
assert.ok(releasePublish.includes('github.event.pull_request.merged == true'), 'unmerged PRs must not publish')
assert.ok(releasePublish.includes('github.event.pull_request.head.repo.full_name == github.repository'), 'tagging must reject foreign release branches')
assert.ok(/branches: \[main, dev(, DEV)?\]/.test(workflow), 'checks should support both long-lived branches')
assert.match(workflow, /push:\s*\n\s*branches: \[main, dev, DEV, UI\]/, 'UI pushes must run source checks')
assert.ok(workflow.indexOf('Generate native transparent Windows icon') < workflow.indexOf('Build Windows development installer'))
assert.match(workflow, /--windows-app/)
assert.doesNotMatch(workflow, /id: windows_icon_audit\s+continue-on-error: true/)
assert.ok(workflow.includes('retention-days: 14'), 'development artifacts should expire after 14 days')
assert.ok(workflow.includes('github.run_number') && workflow.includes('outputs.short-sha'), 'artifact names should identify their build')
assert.ok(workflow.includes('permissions:\n  contents: read') || workflow.includes('permissions:\r\n  contents: read'), 'PR builds should default to read-only permissions')
assert.ok(!workflow.includes('pull_request_target'), 'PR code must not run with target workflow privileges')
assert.ok(workflow.includes('--features dev-channel') && workflow.includes('VITE_APP_CHANNEL: dev'), 'native and frontend channels should agree')
assert.ok(workflow.includes('node scripts/validate-release-tag.mjs'), 'official tags must be validated before packaging')
assert.notEqual(stable.identifier, dev.identifier, 'development storage should use a separate app identifier')
assert.equal(dev.identifier, 'com.zheting.music.dev')
assert.equal(dev.productName, '哲听 Dev')
// pnpm 版本只由 package.json 的 packageManager 决定。以前 workflow 里另有一个
// PNPM_VERSION 传给 pnpm/action-setup，两处一漂移 CI 就报 ERR_PNPM_BAD_PM_VERSION
// （#61 只改 packageManager 时正是这样挂的），所以这里禁止再引入第二个版本源。
assert.doesNotMatch(workflow, /PNPM_VERSION/, 'pnpm version must come only from package.json packageManager')
assert.doesNotMatch(releasePrepare, /pnpm\/action-setup@v\d+\s*\n\s*with:\s*\n\s*version:/, 'release workflows must not pin a second pnpm version')
// dev 的 productName 是中文，而 RPM 包名必须以字母数字/_/% 开头（Tauri 2.13 起直接拒绝并
// 中断整个 Linux 打包），所以 dev 只出 deb；deb 接受中文名。要恢复 dev 的 rpm，必须先把
// dev.productName 换成 ASCII —— 这两处是一个决定，不能只改一边。稳定通道 productName 是
// 'zheting'，deb+rpm 都照旧。
assert.match(workflow, /--features dev-channel --bundles deb(?!,rpm)/, 'dev Linux build must not request rpm')
assert.ok(stable.productName === 'zheting', 'stable package name must stay ASCII so deb and rpm both build')
assert.equal(dev.mainBinaryName, 'zheting-dev')
assert.equal(dev.app.windows[0].devtools, true)
assert.equal(stable.app.windows[0].devtools, false)
assert.equal(stable.bundle.linux.deb.desktopTemplate, 'linux/zheting.desktop')
assert.equal(stable.bundle.linux.deb.files, undefined, 'packages must not install a fixed shared desktop entry')

const sha = 'a'.repeat(40)
const context = (event, ref, overrides = {}) => selectBuildContext({ event, ref, sha, ...overrides })

assert.deepEqual(context('push', 'refs/heads/dev'), {
  channel: 'dev', 'short-sha': 'aaaaaaaa', 'build-windows': 'false', 'build-linux': 'false', publish: 'false',
})
// 仓库开发分支叫 DEV（大写），推送时不能因为大小写被判成非法分支
assert.deepEqual(context('push', 'refs/heads/DEV'), {
  channel: 'dev', 'short-sha': 'aaaaaaaa', 'build-windows': 'false', 'build-linux': 'false', publish: 'false',
})
assert.deepEqual(context('push', 'refs/heads/UI'), {
  channel: 'dev', 'short-sha': 'aaaaaaaa', 'build-windows': 'false', 'build-linux': 'false', publish: 'false',
})
assert.deepEqual(context('push', 'refs/heads/main'), {
  channel: 'stable', 'short-sha': 'aaaaaaaa', 'build-windows': 'false', 'build-linux': 'false', publish: 'false',
})

for (const base of ['dev', 'main']) {
  const pr = context('pull_request', 'refs/pull/12/merge', { base })
  assert.equal(pr.channel, 'dev')
  assert.equal(pr['build-windows'], 'false')
  assert.equal(pr['build-linux'], 'false')
  assert.equal(pr.publish, 'false')
}

const manualNone = context('workflow_dispatch', 'refs/heads/main', { buildWindows: 'false', buildLinux: 'false' })
assert.equal(manualNone['build-windows'], 'false')
assert.equal(manualNone['build-linux'], 'false')

const manualWindows = context('workflow_dispatch', 'refs/heads/main', { buildWindows: 'true', buildLinux: 'false' })
assert.equal(manualWindows['build-windows'], 'true')
assert.equal(manualWindows['build-linux'], 'false')

const manualLinux = context('workflow_dispatch', 'refs/heads/dev', { buildWindows: 'false', buildLinux: 'true' })
assert.equal(manualLinux['build-windows'], 'false')
assert.equal(manualLinux['build-linux'], 'true')

const manualBoth = context('workflow_dispatch', 'refs/heads/dev', { buildWindows: 'true', buildLinux: 'true' })
assert.equal(manualBoth['build-windows'], 'true')
assert.equal(manualBoth['build-linux'], 'true')

for (const branch of ['feat/playback-source-plugins', 'codex/test-installer']) {
  const ref = `refs/heads/${branch}`
  assert.deepEqual(context('workflow_dispatch', ref, { buildWindows: 'true', buildLinux: 'false' }), {
    channel: 'dev', 'short-sha': 'aaaaaaaa', 'build-windows': 'true', 'build-linux': 'false', publish: 'false',
  })
  assert.deepEqual(context('workflow_dispatch', ref), {
    channel: 'dev', 'short-sha': 'aaaaaaaa', 'build-windows': 'false', 'build-linux': 'false', publish: 'false',
  })
  assert.equal(context('workflow_dispatch', ref, { buildLinux: 'true' })['build-linux'], 'true')
  assert.throws(() => context('push', ref), /Only main/)
}

for (const event of ['push', 'workflow_dispatch']) {
  const tag = context(event, 'refs/tags/v1.4.1', { buildWindows: 'false', buildLinux: 'false' })
  assert.equal(tag.channel, 'stable')
  assert.equal(tag['build-windows'], 'true')
  assert.equal(tag['build-linux'], 'true')
  assert.equal(tag.publish, 'true')
}

assert.throws(() => context('push', 'refs/tags/v1.4.1-dev'), /Only main/)
assert.throws(() => context('workflow_dispatch', 'refs/tags/v1.4.1-dev'), /Only main/)
assert.throws(() => context('workflow_dispatch', 'refs/heads/'), /Only main/)
assert.throws(() => context('workflow_dispatch', 'refs/pull/15/merge'), /Only main/)
assert.throws(() => context('pull_request_target', 'refs/heads/main'), /Unsupported/)
assert.throws(() => context('push', 'refs/heads/dev', { sha: 'bad' }), /Invalid build SHA/)

const release = { version: '1.4.1', changelog: '## [1.4.1] - 2026-09-30\r\n', onMain: true }
validateReleaseTag('v1.4.1', release)
assert.throws(() => validateReleaseTag('v1.4.2', release), /source version/)
assert.throws(() => validateReleaseTag('v1.4.1-dev', release), /source version/)
assert.throws(() => validateReleaseTag('v1.4.1', { ...release, onMain: false }), /belong to main/)
assert.throws(() => validateReleaseTag('v1.4.1', { ...release, changelog: '## [Unreleased]' }), /changelog/)

console.log('build workflow self-check passed: checks by default, manual installers, automatic release packaging')
