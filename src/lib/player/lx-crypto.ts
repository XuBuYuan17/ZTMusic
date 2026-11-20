import forge from 'node-forge'

const LIMIT = 64 * 1024

function bytes(value: unknown): string {
  if (!Array.isArray(value) || value.length > LIMIT || value.some(byte => !Number.isInteger(byte) || byte < 0 || byte > 255)) {
    throw new Error('音源加密参数无效或过大')
  }
  return value.map(byte => String.fromCharCode(byte)).join('')
}

function resultBytes(value: string): number[] {
  return Array.from(value, char => char.charCodeAt(0))
}

export function lxCrypto(operation: string, args: unknown[]): string | number[] {
  if (operation === 'randomBytes') {
    const size = args[0]
    if (!Number.isInteger(size) || (size as number) < 0 || (size as number) > LIMIT) throw new Error('音源随机字节数无效')
    return Array.from(crypto.getRandomValues(new Uint8Array(size as number)))
  }
  if (operation === 'md5') {
    if (typeof args[0] !== 'string' || args[0].length > LIMIT) throw new Error('音源摘要参数无效')
    return forge.md.md5.create().update(args[0], 'utf8').digest().toHex()
  }
  if (operation === 'aesEncrypt') {
    const [input, mode, key, iv] = args
    if (typeof mode !== 'string' || !/^aes-(128|192|256)-(cbc|ecb)$/i.test(mode)) throw new Error('音源 AES 模式不受支持')
    const keyBytes = typeof key === 'string' ? forge.util.encodeUtf8(key) : bytes(key)
    if (keyBytes.length * 8 !== Number(mode.split('-')[1])) throw new Error('音源 AES 密钥长度无效')
    const algorithm = `AES-${mode.split('-')[2]!.toUpperCase()}`
    const ivBytes = iv == null ? null : typeof iv === 'string' ? forge.util.encodeUtf8(iv) : bytes(iv)
    if ((algorithm === 'AES-CBC' && ivBytes?.length !== 16) || (algorithm === 'AES-ECB' && ivBytes !== null)) throw new Error('音源 AES 初始向量无效')
    const cipher = forge.cipher.createCipher(algorithm, keyBytes)
    cipher.start({ iv: ivBytes })
    cipher.update(forge.util.createBuffer(bytes(input)))
    if (!cipher.finish()) throw new Error('音源 AES 加密失败')
    return resultBytes(cipher.output.getBytes())
  }
  if (operation === 'rsaEncrypt') {
    const input = bytes(args[0])
    if (input.length > 128 || typeof args[1] !== 'string' || args[1].length > 8192) throw new Error('音源 RSA 参数无效')
    // LX 使用 128 字节左侧补零和 RSA_NO_PADDING，不使用 RSA 默认填充。
    const key = forge.pki.publicKeyFromPem(args[1])
    if (key.n.bitLength() !== 1024) throw new Error('音源 RSA 密钥长度不受支持')
    return resultBytes(key.encrypt(input.padStart(128, '\0'), 'RAW'))
  }
  throw new Error('音源加密方法不受支持')
}
