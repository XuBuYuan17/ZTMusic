import { copyFile, readFile } from 'node:fs/promises'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { resolve } from 'node:path'

const root = fileURLToPath(new URL('..', import.meta.url))
const original = resolve(root, 'public/icon.png')
const mirrors = ['public/favicon.png', 'src-tauri/icons/icon.png'].map(path => resolve(root, path))
const canonical = await readFile(original)
if (process.argv.includes('--check')) {
  for (const path of mirrors) {
    if (!(await readFile(path)).equals(canonical)) throw new Error('Icon mirror differs: ' + path)
  }
  console.log('README, Web and Tauri icon source are identical.')
} else {
  for (const path of mirrors) await copyFile(original, path)
  const result = spawnSync('pnpm', ['tauri', 'icon', 'public/icon.png'], { cwd: root, stdio: 'inherit', shell: process.platform === 'win32' })
  if (result.error) throw result.error
  if (result.status !== 0) process.exit(result.status ?? 1)
  // Tauri may emit its own icon.png; preserve the canonical source exactly.
  await copyFile(original, mirrors[1])
}
