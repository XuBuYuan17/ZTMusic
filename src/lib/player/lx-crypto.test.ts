import assert from 'node:assert/strict'
import { createCipheriv, createHash, generateKeyPairSync, publicEncrypt, constants } from 'node:crypto'
import { lxCrypto } from './lx-crypto.ts'

const input = Buffer.from('音源 compatibility', 'utf8')
const key = Buffer.from('0123456789abcdef')
const iv = Buffer.from('abcdef0123456789')
for (const mode of ['aes-128-cbc', 'aes-128-ecb']) {
  const actualIv = mode.endsWith('cbc') ? iv : null
  const cipher = createCipheriv(mode, key, actualIv)
  const expected = Buffer.concat([cipher.update(input), cipher.final()])
  assert.deepEqual(Buffer.from(lxCrypto('aesEncrypt', [Array.from(input), mode, Array.from(key), actualIv && Array.from(actualIv)]) as number[]), expected)
}
assert.equal(lxCrypto('md5', ['中文 abc']), createHash('md5').update('中文 abc').digest('hex'))
const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 1024 })
const pem = publicKey.export({ type: 'spki', format: 'pem' })
const padded = Buffer.concat([Buffer.alloc(128 - input.length), input])
assert.deepEqual(Buffer.from(lxCrypto('rsaEncrypt', [Array.from(input), pem]) as number[]), publicEncrypt({ key: pem, padding: constants.RSA_NO_PADDING }, padded))
assert.equal((lxCrypto('randomBytes', [32]) as number[]).length, 32)
assert.throws(() => lxCrypto('randomBytes', [65537]), /无效/)
assert.throws(() => lxCrypto('aesEncrypt', [[256], 'aes-128-ecb', Array.from(key), null]), /无效/)
console.log('LX crypto: AES, RSA, MD5, random and bounds passed')
