import assert from 'node:assert/strict'
import { hiddenBiliFolders, setBiliFolderVisible } from './bilibili-folders.ts'

const values = new Map<string, string>()
globalThis.localStorage = { getItem: key => values.get(key) ?? null, setItem: (key, value) => { values.set(key, value) }, removeItem: key => { values.delete(key) } } as Storage
assert.deepEqual(hiddenBiliFolders(), [])
setBiliFolderVisible(123, false)
assert.deepEqual(hiddenBiliFolders(), [123])
setBiliFolderVisible(123, true)
assert.deepEqual(hiddenBiliFolders(), [])
setBiliFolderVisible(-1, false)
assert.deepEqual(hiddenBiliFolders(), [])
console.log('Bilibili folder visibility: defaults, hide, restore and validation passed')
