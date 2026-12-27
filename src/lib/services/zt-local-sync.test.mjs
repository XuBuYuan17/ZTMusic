import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = (path) => readFile(new URL('../../' + path, import.meta.url), 'utf8')
const [service, syncStore, accountStore, settings] = await Promise.all([
  read('lib/services/zt-local-sync.ts'),
  read('lib/stores/zt-sync.svelte.ts'),
  read('lib/stores/zt-account.svelte.ts'),
  read('lib/components/ZtAccountSettings.svelte'),
])

assert.match(service, /invoke<boolean>\('sync_set_session'/, 'session handoff uses the Rust sync_set_session command')
assert.match(service, /invoke<Partial<ZtLocalSyncSummary>>\('sync_now'\)/, 'local library sync uses sync_now')
assert.match(service, /invoke<Partial<ZtLocalSyncStatus>>\('sync_status'\)/, 'local status uses sync_status')
assert.match(service, /invoke\('account_login'/, 'ZT login provisions the local library account')
assert.match(service, /invoke\('account_create'/, 'first login creates the local library account')
assert.match(service, /if \(!isTauriRuntime\(\)\) return \{ supported: false \}/, 'browser preview skips local sync')
assert.match(service, /no active local account/, 'missing local account is treated as unsupported instead of an error')

assert.match(syncStore, /await ztAccount\.syncLocalSession\(\)[\s\S]*await ztLocalSyncRun\(\)/, 'prefs sync hands the session to Rust before running local library sync')
assert.match(syncStore, /if \(localResult\.error\) \{\s*localError = localResult\.error/, 'local library failure is isolated from prefs sync')
assert.match(accountStore, /ztLocalSyncSetSession\(session\.token, session\.user\.id, session\.user\.email\)/, 'restored session re-activates the local account by email')
assert.match(accountStore, /ztLocalEnsureAccount\(email, password/, 'login creates or verifies the local library account')
assert.match(settings, /本地曲库待同步/, 'settings card shows the local library pending count')
assert.match(settings, /ztSync\.localError/, 'settings card shows local library errors separately')
console.log('zt local sync: command wiring, account provisioning and UI status passed')
