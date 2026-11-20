import assert from 'node:assert/strict'

const store = new Map<string, string>()
globalThis.localStorage = {
  getItem: (key: string) => store.get(key) ?? null,
  setItem: (key: string, value: string) => { store.set(key, String(value)) },
  removeItem: (key: string) => { store.delete(key) },
} as unknown as Storage

const { dbSettings } = await import('./settings.ts')

await dbSettings.set('theme', 'dark')
assert.equal(await dbSettings.get('theme'), 'dark')
await dbSettings.setJson('message-state', { id: 42 })
assert.deepEqual(await dbSettings.getJson<{ id: number }>('message-state'), { id: 42 })
await dbSettings.remove('theme')
assert.equal(await dbSettings.get('theme', 'system'), 'system')

const setItem = localStorage.setItem
const removeItem = localStorage.removeItem
localStorage.setItem = () => { throw new Error('storage full') }
await assert.rejects(dbSettings.set('message-state', 'new value'), /storage full/)
assert.equal(store.get('message-state'), JSON.stringify({ id: 42 }), 'failed write preserves previous state')
localStorage.setItem = setItem
localStorage.removeItem = () => { throw new Error('storage denied') }
await assert.rejects(dbSettings.remove('message-state'), /storage denied/)
assert.equal(store.get('message-state'), JSON.stringify({ id: 42 }), 'failed remove is reported')
localStorage.removeItem = removeItem

console.log('db settings fallback and write failure: passed')
