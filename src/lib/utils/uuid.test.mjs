import assert from 'node:assert/strict'
import { createUuid } from './uuid.ts'

const originalCrypto = globalThis.crypto
try {
  Object.defineProperty(globalThis, 'crypto', {
    configurable: true,
    value: { getRandomValues: bytes => bytes.fill(0) },
  })
  assert.equal(createUuid(), '00000000-0000-4000-8000-000000000000')

  Object.defineProperty(globalThis, 'crypto', {
    configurable: true,
    value: { randomUUID: () => 'native-uuid', getRandomValues: () => { throw new Error('unexpected fallback') } },
  })
  assert.equal(createUuid(), 'native-uuid')
} finally {
  Object.defineProperty(globalThis, 'crypto', { configurable: true, value: originalCrypto })
}

console.log('UUID: legacy Web Crypto fallback and native path passed')
