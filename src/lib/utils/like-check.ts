/**
 * Read a like-check response, returning `null` when the payload is unusable
 * (auth error, gateway error, unknown shape) so callers can fall back to /likelist.
 */
export function readLikeCheck(res: unknown, id: string | number): boolean | null {
  if (typeof res === 'boolean') return res
  if (!res || typeof res !== 'object') return null
  if (Array.isArray(res)) return parseLikeCheck(res, id)
  const root = res as Record<string, unknown>
  if ('code' in root && Number(root.code) !== 200) return null
  const data: unknown = root.data ?? root.result ?? res
  if (typeof data === 'boolean') return data
  if (Array.isArray(data)) return parseLikeCheck(res, id)
  if (data && typeof data === 'object') {
    const record = data as Record<string, unknown>
    if (String(id) in record || Array.isArray(record.songIds) || Array.isArray(record.ids)
      || 'liked' in record || 'like' in record || 'isLike' in record) {
      return parseLikeCheck(res, id)
    }
  }
  return null
}

/**
 * parseLikeCheck — normalise the many shapes NCM's like-check endpoint returns
 * into a plain boolean for a given track id.
 *
 * Kept pure (no runes / store imports) so it can be unit-tested under node.
 */
export function parseLikeCheck(res: unknown, id: string | number): boolean {
  const root = res !== null && typeof res === 'object' && !Array.isArray(res)
    ? res as Record<string, unknown>
    : null
  const data: unknown = root ? (root.data ?? root.result ?? res) : res
  if (typeof data === 'boolean') return data
  if (Array.isArray(data)) {
    // /song/like/check 的实际语义：返回「传入的 ids 里被标记为喜爱的那些」，就是个纯 id 数组。
    // 原实现只认 [{id,liked}] / [true]，纯 id 数组会一路落到 Boolean(undefined) → 红心永远不亮
    if (data.every(value => typeof value === 'string' || typeof value === 'number')) {
      return data.some(value => String(value) === String(id))
    }
    const item = data.find((value) => {
      const record = value !== null && typeof value === 'object' ? value as Record<string, unknown> : null
      return !!record && (record.id === id || record.songId === id)
    }) ?? data[0]
    if (typeof item === 'boolean') return item
    const flags = item !== null && typeof item === 'object' ? item as Record<string, unknown> : null
    return Boolean(flags?.liked ?? flags?.like ?? flags?.isLike ?? flags?.success)
  }
  if (data !== null && typeof data === 'object') {
    const record = data as Record<string, unknown>
    if (id in record) return Boolean(record[id])
    // songIds: /song/like/check 的另一种包装；ids: /likelist 的字段名
    const list = record.songIds ?? record.ids
    if (Array.isArray(list)) return list.some(value => String(value) === String(id))
    return Boolean(record.liked ?? record.like ?? record.isLike ?? record.success)
  }
  return false
}
