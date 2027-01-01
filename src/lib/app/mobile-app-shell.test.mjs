import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../../../' + path, import.meta.url), 'utf8')
const [html, main, root, mobileApp, app, desktopHost, viteConfig, pkg, tsconfig] = await Promise.all([
  read('apps/mobile/index.html'),
  read('apps/mobile/src/main.ts'),
  read('apps/mobile/src/MobileRoot.svelte'),
  read('apps/mobile/src/components/MobileApp.svelte'),
  read('src/App.svelte'),
  read('src/lib/components/layout/DesktopPageHost.svelte'),
  read('apps/mobile/vite.config.mjs'),
  read('package.json'),
  read('tsconfig.json'),
])

assert.match(html, /<html[^>]*data-app="mobile"/, 'mobile app html marks data-app="mobile"')
assert.match(html, /root\.classList\.add\('mobile-runtime'\)/, 'mobile app html forces mobile-runtime before paint')
assert.match(html, /src="\/src\/main\.ts"/, 'mobile app entry points at apps/mobile/src/main.ts')
assert.match(main, /import MobileRoot from '\.\/MobileRoot\.svelte'/, 'mobile entry mounts its own MobileRoot')
assert.match(main, /document\.documentElement\.dataset\.app = 'mobile'/, 'mobile entry asserts the app marker')
assert.match(main, /installMobileResumeGuard\(\)/, 'mobile entry installs the resume guard')
assert.match(main, /LaunchAnimation/, 'mobile entry keeps the shared launch animation')

assert.doesNotMatch(root, /DesktopPageHost|PlayerMorph|WindowTitleBar/, 'mobile root must not pull desktop page host or desktop player pieces')
assert.match(root, /import MobileApp from/, 'mobile root hosts MobileApp')
assert.match(root, /<Sidebar[\s\S]*?inDrawer=\{true\}/, 'mobile root reuses Sidebar in drawer mode')
assert.match(root, /<PlayerSurface mobile=\{true\}/, 'mobile root mounts the mobile player surface')
assert.match(root, /inert=\{showSheet \|\| showQueuePanel \|\| showLogin \|\| showFollowDialog\}/, 'mobile overlays inert the shell')
assert.match(root, /provideLayoutSurface\('mobile'\)/, 'mobile root fixes the layout surface to mobile')
assert.match(mobileApp, /provideLayoutSurface\('mobile'\)/, 'mobile app pages always render the mobile layout surface')
assert.match(desktopHost, /provideLayoutSurface\('desktop'\)/, 'desktop page host fixes the layout surface to desktop')
assert.match(app, /provideLayoutSurface\(\(\) => \(isMobile \? 'mobile' : 'desktop'\)\)/, 'shared desktop shell keeps its explicit layout surface')

assert.match(viteConfig, /root:\s*mobileRoot/, 'mobile vite config roots at apps/mobile')
assert.match(viteConfig, /port:\s*5178/, 'mobile dev server uses its own port')
assert.match(viteConfig, /outDir:\s*`\$\{mobileRoot\}dist`/, 'mobile build writes apps/mobile/dist')
assert.match(pkg, /"dev:mobile":\s*"vite --config apps\/mobile\/vite\.config\.mjs"/, 'root exposes dev:mobile')
assert.match(pkg, /"build:mobile":\s*"vite build --config apps\/mobile\/vite\.config\.mjs"/, 'root exposes build:mobile')
assert.match(pkg, /"verify": "[^"]*pnpm build:mobile/, 'source verification also builds the standalone mobile app')
assert.match(tsconfig, /apps\/mobile\/src\/\*\*\/\*\.svelte/, 'svelte-check covers the mobile app')

globalThis.document = { documentElement: { dataset: { app: 'mobile' } } }
const { shouldUseMobileLayout } = await import('../utils/layout-mode.ts')
assert.equal(shouldUseMobileLayout(1920, 1080, 'pc'), true, 'mobile app shell stays in mobile layout on any window size or setting')
globalThis.document.documentElement.dataset.app = ''
assert.equal(shouldUseMobileLayout(1920, 1080, 'auto'), false, 'shared app desktop layout is unchanged without the marker')

console.log('mobile app shell: independent entry, build config and layout marker passed')
