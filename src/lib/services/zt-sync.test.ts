import assert from 'node:assert/strict'
import {
  applyLocalSyncPrefs,
  collectLocalSyncPrefs,
  decideSyncAction,
  defaultSyncMeta,
  normalizeSyncPrefs,
  parsePbDate,
  pbDateTime,
  readRemotePrefs,
  remoteTimestampMs,
  snapshotKey,
  type ZtRemotePrefsRecord,
  type ZtSyncPrefs,
} from './zt-sync.ts'

const store = new Map<string, string>()
globalThis.localStorage = {
  getItem: (key: string) => store.get(key) ?? null,
  setItem: (key: string, value: string) => { store.set(key, String(value)) },
  removeItem: (key: string) => { store.delete(key) },
  clear: () => store.clear(),
  key: (index: number) => [...store.keys()][index] ?? null,
  get length() { return store.size },
} as Storage

const local: ZtSyncPrefs = collectLocalSyncPrefs()
assert.equal(local.theme, 'dark')
assert.equal(local.accentTheme, 'red')
assert.equal(local.mobileDock.layout, 'classic')

const applied = applyLocalSyncPrefs({ theme: 'light', accentTheme: 'violet', mobileDock: { layout: 'floating', labels: false, tabs: ['explore', 'search', 'settings'], icons: { search: 'search' } } })
assert.equal(applied?.theme, 'light')
assert.equal(collectLocalSyncPrefs().theme, 'light')
assert.equal(collectLocalSyncPrefs().accentTheme, 'violet')
assert.equal(collectLocalSyncPrefs().mobileDock.layout, 'floating')
assert.equal(collectLocalSyncPrefs().mobileDock.labels, false)
const normalized = collectLocalSyncPrefs()
assert.equal(snapshotKey(normalized), snapshotKey({ ...normalized }))

const merged = normalizeSyncPrefs({ theme: 'light' }, local)
assert.equal(merged?.theme, 'light')
assert.equal(merged?.accentTheme, local.accentTheme)
assert.equal(merged?.mobileDock.layout, local.mobileDock.layout)
assert.equal(normalizeSyncPrefs(null, local), null)

const ms = Date.UTC(2026, 11, 27, 8, 30, 0)
const stamp = pbDateTime(ms)
assert.match(stamp, /^2026-12-27 08:30:00\.000$/)
assert.equal(parsePbDate(stamp), ms)

const base: ZtSyncPrefs = { theme: 'light', accentTheme: 'blue', mobileDock: local.mobileDock }
const meta = { ...defaultSyncMeta(), localChangedAt: ms }
const remote = (updated: string, originUpdated: string, prefs: ZtSyncPrefs): ZtRemotePrefsRecord => ({
  id: 'rec1',
  updated,
  originUpdated,
  schemaVersion: 1,
  payload: { prefs, updatedAt: parsePbDate(originUpdated) },
})

assert.deepEqual(decideSyncAction(null, base, { ...meta, localChangedAt: 0 }, 1000), { kind: 'push-create', originMs: 1000 })
assert.deepEqual(decideSyncAction(null, base, meta, 1000), { kind: 'push-create', originMs: ms })

const same = remote(pbDateTime(ms + 1000), pbDateTime(ms), base)
assert.equal(remoteTimestampMs(same), ms)
assert.equal(decideSyncAction(same, base, meta).kind, 'none')

const remoteNewer = remote(pbDateTime(ms + 5000), pbDateTime(ms + 5000), { ...base, theme: 'dark' })
const pull = decideSyncAction(remoteNewer, base, meta)
assert.equal(pull.kind, 'pull')
assert.equal(pull.kind === 'pull' && pull.prefs.theme, 'dark')

const sameContent = remote(pbDateTime(ms + 5000), pbDateTime(ms + 5000), base)
assert.equal(decideSyncAction(sameContent, base, meta).kind, 'none')

const localNewer = remote(pbDateTime(ms - 5000), pbDateTime(ms - 5000), { ...base, accentTheme: 'red' })
const push = decideSyncAction(localNewer, base, meta)
assert.equal(push.kind, 'push-update')
assert.equal(push.kind === 'push-update' && push.originMs, ms)

const broken = { id: 'rec2', updated: pbDateTime(ms + 1000), payload: null } satisfies ZtRemotePrefsRecord
assert.equal(decideSyncAction(broken, base, meta).kind, 'push-update')

const partial = readRemotePrefs({ id: 'r', updated: pbDateTime(ms), payload: { prefs: { theme: 'light' } } }, base)
assert.equal(partial?.theme, 'light')
assert.equal(partial?.accentTheme, base.accentTheme)
assert.equal(readRemotePrefs({ id: 'r', updated: pbDateTime(ms), payload: { prefs: {} } }, base), null)

console.log('zt sync: prefs collection, merge and LWW decisions passed')
