import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { stripTypeScriptTypes } from 'node:module'
import { runInNewContext } from 'node:vm'

const source = stripTypeScriptTypes((await readFile(new URL('./settings.ts', import.meta.url), 'utf8'))
  .replace(/^import .*\r?\n/gm, '').replace(/^export /gm, ''))
let logs = 0
const database = { sql: async () => { throw new Error('database write failed') } }
const { dbSettings } = runInNewContext(`${source}\n;({ dbSettings })`, {
  ensureDB: async () => true,
  isReady: () => true,
  getDB: () => database,
  debugLog: () => { logs++ },
  describeError: (error: Error) => error.message,
}) as { dbSettings: { set(key: string, value: unknown): Promise<void>; remove(key: string): Promise<void> } }

await assert.rejects(dbSettings.set('message-state', '{}'), /database write failed/)
await assert.rejects(dbSettings.remove('message-state'), /database write failed/)
assert.equal(logs, 2, 'SQLite write errors are logged and propagated')
console.log('db settings SQLite write errors: passed')
