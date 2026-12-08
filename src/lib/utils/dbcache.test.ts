import assert from 'node:assert/strict'
import { dbApiRead, dbGetStats, dbClearAll, dbCleanExpired, dbTrimApiCache } from './dbcache.ts'

// A controlled IndexedDB connection verifies connection reuse and transaction completion.
let opens = 0
let closes = 0
const transactions: Array<{ stores: string[]; mode: string; tx: Record<string, any> }> = []
const connections: Array<Record<string, any>> = []
globalThis.indexedDB = {
  open() {
    opens++
    const db: Record<string, any> = {
      close() { closes++ },
      transaction(stores: string | string[], mode = 'readonly') {
        const names = typeof stores === 'string' ? [stores] : stores
        const tx: Record<string, any> = {
          objectStore(name: string) {
            return {
              get() { const req: Record<string, any> = { result: { value: 'cached', expiresAt: Date.now() + 10000 } }; queueMicrotask(() => req.onsuccess()); return req },
              count() { const req: Record<string, any> = { result: name === 'api_cache' ? 2 : 3 }; queueMicrotask(() => req.onsuccess()); return req },
              clear() {},
              index() { return { openCursor() { return {} } } },
              openCursor() { return {} },
            }
          },
        }
        transactions.push({ stores: names, mode, tx })
        return tx
      },
    }
    connections.push(db)
    const req: Record<string, any> = { result: db }
    queueMicrotask(() => req.onsuccess())
    return req
  },
} as unknown as IDBFactory
globalThis.IDBKeyRange = { upperBound: (value: number) => value } as unknown as typeof IDBKeyRange

assert.deepEqual(await Promise.all([dbApiRead('a'), dbApiRead('b')]), ['cached', 'cached'])
assert.equal(opens, 1, 'concurrent callers share one open request')
assert.deepEqual(await dbGetStats(), { apiCache: 2, urlCache: 3, available: true })
assert.deepEqual(transactions.at(-1)!.stores, ['api_cache', 'song_urls'], 'stats use a single transaction')
assert.equal(opens, 1, 'later operations reuse the connection')

async function assertCompletesWithTransaction(operation: () => Promise<void>, stores: string[]) {
  let done = false
  const promise = operation().then(() => { done = true })
  await new Promise(resolve => setImmediate(resolve))
  const last = transactions.at(-1)!
  assert.deepEqual(last.stores, stores)
  assert.equal(last.mode, 'readwrite')
  assert.equal(done, false, 'operation must wait for its transaction')
  last.tx.oncomplete()
  await promise
}
await assertCompletesWithTransaction(dbClearAll, ['api_cache', 'song_urls'])
await assertCompletesWithTransaction(dbCleanExpired, ['api_cache'])
await assertCompletesWithTransaction(() => dbTrimApiCache(1024), ['api_cache'])
assert.equal(closes, 0, 'trimming does not close the shared connection')

connections[0]!.onversionchange()
assert.equal(closes, 1, 'database upgrades release the old connection')
assert.equal(await dbApiRead('c'), 'cached')
assert.equal(opens, 2, 'the next operation reopens the database')
connections[1]!.onclose()
await dbApiRead('d')
assert.equal(opens, 3, 'unexpected close invalidates the shared connection')
console.log('IndexedDB: shared connection, transaction completion and reconnect passed')
