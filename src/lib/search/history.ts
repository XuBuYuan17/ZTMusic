const KEY = 'search_history_v1'
const LIMIT = 8

function storage(): Storage | null {
  try { return typeof localStorage === 'undefined' ? null : localStorage } catch { return null }
}

export function readSearchHistory(): string[] {
  try {
    const value = JSON.parse(storage()?.getItem(KEY) ?? '[]')
    return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string' && item.trim() !== '').slice(0, LIMIT) : []
  } catch { return [] }
}

function write(terms: string[]): string[] {
  const next = terms.slice(0, LIMIT)
  try { storage()?.setItem(KEY, JSON.stringify(next)) } catch { /* 存不下就只在内存里生效 */ }
  return next
}

export function rememberSearch(term: string, current: string[]): string[] {
  const value = String(term || '').trim()
  if (!value) return current
  return write([value, ...current.filter(item => item !== value)])
}

export function forgetSearch(term: string, current: string[]): string[] {
  return write(current.filter(item => item !== term))
}

export function clearSearchHistory(): string[] {
  return write([])
}
