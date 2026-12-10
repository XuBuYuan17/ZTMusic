import { spawnSync } from 'node:child_process'
import { cp, mkdir, readFile, writeFile } from 'node:fs/promises'
import { existsSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { resolve } from 'node:path'

const root = fileURLToPath(new URL('..', import.meta.url))
const python = process.env.PYTHON || 'python'
const check = process.argv.includes('--check')
function run(command, args) {
  const result = spawnSync(command, args, { cwd: root, stdio: 'inherit', shell: process.platform === 'win32' && command === 'pnpm' })
  if (result.error) throw result.error
  if (result.status !== 0) process.exit(result.status ?? 1)
}
if (check) {
  run(python, ['scripts/generate-app-icons.py', '--check'])
} else {
  // Build the separate master, generate Tauri's additional platform resources,
  // then restore our precise desktop and Android geometry over CLI defaults.
  run(python, ['scripts/generate-app-icons.py'])
  run('pnpm', ['tauri', 'icon', 'public/app-icon.png'])
  run(python, ['scripts/generate-app-icons.py'])
  const base = resolve(root, 'src-tauri/icons/android')
  const values = resolve(base, 'values/ic_launcher_background.xml')
  await writeFile(values, '<?xml version="1.0" encoding="utf-8"?>\n<resources><color name="ic_launcher_background">#ffffff</color></resources>\n')
  const adaptive = '<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n  <background android:drawable="@color/ic_launcher_background"/>\n  <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n</adaptive-icon>\n'
  await mkdir(resolve(base, 'mipmap-anydpi-v26'), { recursive: true })
  for (const name of ['ic_launcher.xml', 'ic_launcher_round.xml']) await writeFile(resolve(base, 'mipmap-anydpi-v26', name), adaptive)
  const generated = resolve(root, 'src-tauri/gen/android/app/src/main/res')
  if (existsSync(generated)) await cp(base, generated, { recursive: true, force: true })
  console.log('Generated separate README-derived application resources.')
}
