import { cp, copyFile, mkdir, readFile, writeFile } from 'node:fs/promises'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const project = resolve(process.argv[2] || resolve(root, 'src-tauri/gen/android'))
const app = resolve(project, 'app')
const source = resolve(root, 'src-tauri/android')
const gradlePath = resolve(app, 'build.gradle.kts')
let gradle = await readFile(gradlePath, 'utf8')
const packageName = gradle.match(/namespace\s*=\s*"([A-Za-z0-9_.]+)"/)?.[1]
if (!packageName) throw new Error('Generated Android namespace was not found')
const mainDirectory = resolve(app, 'src/main')
const activityPath = resolve(mainDirectory, 'java', ...packageName.split('.'), 'MainActivity.kt')
await mkdir(dirname(activityPath), { recursive: true })
await writeFile(activityPath, (await readFile(resolve(source, 'MainActivity.kt'), 'utf8')).replace('__PACKAGE__', packageName))
await cp(resolve(source, 'res'), resolve(mainDirectory, 'res'), { recursive: true })
await copyFile(resolve(root, 'src-tauri/icons/android-foreground.png'), resolve(mainDirectory, 'res/drawable/zt_portrait.png'))

const manifestPath = resolve(mainDirectory, 'AndroidManifest.xml')
let manifest = await readFile(manifestPath, 'utf8')
if (!manifest.includes('android.permission.CAMERA')) {
  manifest = manifest.replace(/<application\b/, '<uses-permission android:name="android.permission.CAMERA" />\n    <uses-feature android:name="android.hardware.camera" android:required="false" />\n    <application')
}
const application = manifest.match(/<application(?=\s|>)[^>]*>/s)?.[0]
if (!application) throw new Error('Generated application element was not found')
if (application.endsWith('/>')) throw new Error('Self-closing application element cannot hold Android components')
const normalizedApplication = application
  .replace(/\s+android:hardwareAccelerated\s*=\s*(["']).*?\1/s, '')
  .replace(/>$/, '\n        android:hardwareAccelerated="true">')
manifest = manifest.replace(application, () => normalizedApplication)
const launcher = manifest.match(/<activity(?=\s|>)[^>]*>/gs)
  ?.find(activity => /\bandroid:name\s*=\s*(["'])\.MainActivity\1/.test(activity))
if (!launcher) throw new Error('Generated MainActivity launcher was not found')
const existingSoftInputMode = launcher.match(/\bandroid:windowSoftInputMode\s*=\s*(["'])(.*?)\1/s)?.[2] ?? ''
const softInputMode = [
  ...existingSoftInputMode.split('|').map(mode => mode.trim()).filter(mode => mode && !mode.startsWith('adjust')),
  'adjustResize',
].join('|')
const themed = launcher
  .replace(/\s+android:theme\s*=\s*(["']).*?\1/s, '')
  .replace(/\s+android:windowSoftInputMode\s*=\s*(["']).*?\1/s, '')
  .replace(/\s+android:hardwareAccelerated\s*=\s*(["']).*?\1/s, '')
  .replace(/>$/, `\n            android:theme="@style/Theme.ZTMusic.Starting"\n            android:windowSoftInputMode="${softInputMode}"\n            android:hardwareAccelerated="true">`)
manifest = manifest.replace(launcher, () => themed)
await writeFile(manifestPath, manifest)
if (!gradle.includes('androidx.core:core-splashscreen:')) {
  gradle = gradle.replace(/dependencies\s*\{/, 'dependencies {\n    implementation("androidx.core:core-splashscreen:1.0.1")')
  await writeFile(gradlePath, gradle)
}
console.log('System SplashScreen and shared adaptive portrait configured for ' + packageName)
