import { biliCall } from './bilibili-transport.ts'
import { lxCrypto } from './lx-crypto.ts'

// WBI permutation and test vectors: Jmiao11/bili-music, MIT, commit 4ba24178dd8626fc1322cf38a296b731ecf650a0, src-tauri/src/wbi.rs.
const MIXIN = [46,47,18,2,53,8,23,32,15,50,10,31,58,3,45,35,27,43,5,49,33,9,42,19,29,28,14,39,12,38,41,13,37,48,7,16,24,55,40,61,26,17,0,1,60,51,30,4,22,25,54,21,56,59,6,63,57,62,11,36,20,34,44,52]

export function wbiMixin(image: string, sub: string): string {
  const name = (url: string) => {
    const parsed = new URL(url)
    if (parsed.protocol !== 'https:' || parsed.hostname !== 'i0.hdslb.com') throw new Error('B 站搜索参数无效')
    return (parsed.pathname.split('/').pop() || '').split('.')[0] || ''
  }
  const raw = name(image) + name(sub)
  if (!/^[a-f0-9]{64}$/i.test(raw)) throw new Error('B 站搜索参数无效')
  return MIXIN.slice(0, 32).map(index => raw[index]).join('')
}

export function signWbi(params: Record<string, string>, mixin: string, timestamp: number): string {
  const values: Record<string, string> = { ...params, wts: String(timestamp) }
  const query = Object.keys(values).sort().map(key => `${encodeURIComponent(key)}=${encodeURIComponent(values[key]!.replace(/[!'()*]/g, ''))}`).join('&')
  return `${query}&w_rid=${lxCrypto('md5', [query + mixin])}`
}

export interface BiliSearchResult { bvid: string; title: string; uploader: string; duration: string; cover: string }

export async function searchBilibili(keyword: string): Promise<BiliSearchResult[]> {
  const text = keyword.trim()
  if (!text || text.length > 100) throw new Error('搜索内容须为 1 至 100 个字符')
  const keys = await biliCall<{ image: string; sub: string }>('bili_wbi_keys')
  const query = signWbi({ keyword: text, page: '1', search_type: 'video' }, wbiMixin(keys.image, keys.sub), Math.floor(Date.now() / 1000))
  return biliCall<BiliSearchResult[]>('bili_search', { query })
}
