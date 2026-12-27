import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { stripTypeScriptTypes } from 'node:module'
import { runInNewContext } from 'node:vm'
import { DatabaseSync } from 'node:sqlite'
import { LIMITS, STORAGE_KEYS } from '../utils/constants.ts'
import type { dbHistory as History } from './history.ts'

const script = async (file: string) => stripTypeScriptTypes((await readFile(new URL(file, import.meta.url), 'utf8'))
  .replace(/^import .*\r?\n/gm, '').replace(/^export /gm, '')
  .replace("await import('sqlocal')", '({ SQLocal: TestSQLocal })'))
const source = `${await script('./init.ts')}\n${await script('./history.ts')}`

function harness({
  native = true, isolated = false, storageType = 'opfs', infoError = false, schemaError = false,
  historyColumns = ['play_count', 'source', 'local_id', 'webdav_id', 'remote_url', 'webdav_base_url', 'webdav_username', 'file_name', 'relative_path', 'mime', 'file_size'],
  urlColumns = ['expires_at'], alterError = '', raceColumn = '', database = null as DatabaseSync | null,
  store = new Map<string, string>(),
} = {}) {
  const calls: string[] = []
  let created = 0, destroyed = 0, migrations = 0
  const columns: Record<string, Set<string>> = { play_history: new Set(historyColumns), song_urls: new Set(urlColumns) }
  class TestSQLocal {
    constructor() { created++ }
    async getDatabaseInfo() {
      if (infoError) throw new Error('database info unavailable')
      return { storageType, persisted: false }
    }
    async destroy() { destroyed++ }
    async sql(statement: string) {
      calls.push(statement)
      if (schemaError) throw new Error('schema unavailable')
      if (database) return database.prepare(statement).all() as Record<string, unknown>[]
      const query = /^PRAGMA table_info\((\w+)\)/.exec(statement)
      if (query) return Array.from(columns[query[1]!] || [], name => ({ name }))
      const alter = /^ALTER TABLE (\w+) ADD COLUMN (\w+)/.exec(statement)
      if (alter) {
        const [, table, name] = alter
        if (name === raceColumn) { columns[table!]!.add(name); throw new Error('column added by another window') }
        if (name === alterError) throw new Error('database write failed')
        columns[table!]!.add(name!)
      }
      return []
    }
  }
  const api = runInNewContext(`${source}\n;({ ensureDB, getDB, getDBBackend, dbHistory })`, {
    window: { __TAURI_INTERNALS__: native ? {} : undefined, dispatchEvent: () => true },
    crossOriginIsolated: isolated, isTauriRuntime: () => native,
    TestSQLocal, LIMITS, STORAGE_KEYS, Event,
    debugLog() {}, describeError: (error: Error) => error.message,
    normalizeImageUrl: (value: string) => value,
    getStorage: (key: string, fallback: string) => store.get(key) ?? fallback,
    getStorageJson: (key: string, fallback: unknown) => store.has(key) ? JSON.parse(store.get(key)!) : fallback,
    setStorage: (key: string, value: unknown) => store.set(key, typeof value === 'object' ? JSON.stringify(value) : String(value)),
    removeStorage: (key: string) => { store.delete(key) },
    LEGACY_MESSAGE_READ_STATE_KEY: 'zheting-message-read-state',
    migrateLegacyData: async () => { migrations++ },
  }) as {
    ensureDB(): Promise<boolean>; getDB(): unknown; getDBBackend(): string; dbHistory: typeof History;
  }
  return { ...api, store, calls, counts: () => ({ created, destroyed, migrations }) }
}

for (const native of [false, true]) {
  const store = new Map([[STORAGE_KEYS.LOCAL_HISTORY, JSON.stringify([{ id: 101, name: 'Saved song', artists: [] }])]])
  const app = harness({ native, store })
  assert.deepEqual(await Promise.all([app.ensureDB(), app.ensureDB()]), [false, false], 'non-isolated WebViews must use persistent fallback storage')
  assert.equal(app.getDBBackend(), 'fallback')
  assert.equal(app.getDB(), null)
  assert.deepEqual(app.counts(), { created: 0, destroyed: 0, migrations: 0 }, 'do not create a temporary SQLocal database or migrate history into it')
  assert.equal(store.get('db_fallback_reason'), 'cross_origin_isolation_unavailable')
  await app.dbHistory.add({ id: 202, name: 'New song', ar: [], al: {} })
  assert.deepEqual(Array.from(await app.dbHistory.list(), entry => entry.id), [202, 101])

  const restarted = harness({ native, store })
  assert.deepEqual(Array.from(await restarted.dbHistory.list(), entry => entry.id), [202, 101], 'old and new history must survive a fresh application session')
}

for (const storageType of ['memory', 'session', 'unknown']) {
  const store = new Map([[STORAGE_KEYS.LOCAL_HISTORY, JSON.stringify([{ id: 303, name: 'Keep me' }])]])
  const app = harness({ isolated: true, storageType, store })
  assert.equal(await app.ensureDB(), false, 'successful SQL queries do not prove OPFS persistence')
  assert.equal(app.getDBBackend(), 'fallback')
  assert.equal(app.getDB(), null)
  assert.deepEqual(app.counts(), { created: 1, destroyed: 1, migrations: 0 })
  assert.deepEqual(app.calls, [], 'reject temporary storage before creating schemas or removing legacy history')
  assert.equal(JSON.parse(store.get(STORAGE_KEYS.LOCAL_HISTORY)!)[0].id, 303)
}

for (const failure of ['infoError', 'schemaError'] as const) {
  const app = harness({ isolated: true, [failure]: true })
  assert.equal(await app.ensureDB(), false)
  assert.equal(app.getDB(), null)
  assert.equal(app.counts().destroyed, 1, 'release SQLocal resources when initialization fails')
}

{
  const app = harness({ isolated: true })
  assert.deepEqual(await Promise.all([app.ensureDB(), app.ensureDB()]), [true, true])
  assert.equal(app.getDBBackend(), 'sqlite')
  assert.ok(app.getDB())
  assert.deepEqual(app.counts(), { created: 1, destroyed: 0, migrations: 1 }, 'OPFS remains usable without requesting storage permission')
  assert.equal(app.calls.some(statement => statement.startsWith('ALTER TABLE')), false, 'existing columns do not need ALTER attempts')
}

{
  const store = new Map([[STORAGE_KEYS.LOCAL_HISTORY, JSON.stringify([{ id: 404, name: 'Keep old history' }])]])
  const app = harness({ isolated: true, historyColumns: [], alterError: 'source', store })
  assert.equal(await app.ensureDB(), false, 'unexpected schema errors must not mark SQLite ready')
  assert.equal(app.getDBBackend(), 'fallback')
  assert.equal(app.counts().migrations, 0)
  assert.equal(JSON.parse(store.get(STORAGE_KEYS.LOCAL_HISTORY)!)[0].id, 404, 'failed schema change preserves legacy history')
}

{
  const app = harness({ isolated: true, historyColumns: [], raceColumn: 'source' })
  assert.equal(await app.ensureDB(), true, 'a column added concurrently is accepted after checking the schema')
  assert.equal(app.calls.filter(statement => statement === 'PRAGMA table_info(play_history)').length, 2)
  assert.equal(app.counts().migrations, 1)
}

{
  const database = new DatabaseSync(':memory:')
  database.exec(`CREATE TABLE play_history (id INTEGER PRIMARY KEY, song_id INTEGER NOT NULL, name TEXT NOT NULL, artists TEXT, album TEXT, pic_url TEXT, duration INTEGER, played_at INTEGER NOT NULL, remote_url TEXT, webdav_base_url TEXT, webdav_username TEXT);
    INSERT INTO play_history (song_id, name, played_at, remote_url, webdav_base_url, webdav_username)
      VALUES (101, 'Saved song', 1, 'https://cdn.example/signed', 'https://dav.example/', 'alice');
    CREATE TABLE song_urls (song_id INTEGER PRIMARY KEY, urls TEXT NOT NULL, saved_at INTEGER NOT NULL);
    INSERT INTO song_urls (song_id, urls, saved_at) VALUES (9, '{"urls":["https://cdn.example/signed"]}', 1);`)
  const app = harness({ isolated: true, database })
  assert.equal(await app.ensureDB(), true, 'real SQLite accepts migration from the older schema')
  const historyColumns = database.prepare('PRAGMA table_info(play_history)').all().map(column => column.name)
  const urlColumns = database.prepare('PRAGMA table_info(song_urls)').all().map(column => column.name)
  assert.ok(historyColumns.includes('play_count') && historyColumns.includes('webdav_id'))
  assert.ok(urlColumns.includes('expires_at'))
  assert.equal(database.prepare('SELECT name FROM play_history WHERE song_id = 101').get()?.name, 'Saved song')
  const scrubbed = database.prepare('SELECT remote_url, webdav_base_url, webdav_username FROM play_history WHERE song_id = 101').get() as Record<string, unknown>
  assert.deepEqual({ ...scrubbed }, { remote_url: '', webdav_base_url: '', webdav_username: '' }, 'startup scrubs WebDAV/signed metadata from play_history')
  assert.equal(database.prepare('SELECT COUNT(*) AS cnt FROM song_urls').get()?.cnt, 0, 'startup purges legacy signed URL rows')
  database.close()
}

console.log('Database persistence: WebView isolation, temporary SQLocal rejection, restart retention and persistent OPFS passed')
