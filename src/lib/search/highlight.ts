export interface HighlightPart {
  text: string
  match: boolean
}

export function highlightParts(text: string, keyword: string): HighlightPart[] {
  const source = String(text || '')
  const query = String(keyword || '').trim()
  if (!source) return []
  if (!query) return [{ text: source, match: false }]
  const escaped = query.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
  const regex = new RegExp(escaped, 'gi')
  const parts: HighlightPart[] = []
  let last = 0
  for (const match of source.matchAll(regex)) {
    const start = match.index ?? 0
    if (start > last) parts.push({ text: source.slice(last, start), match: false })
    parts.push({ text: match[0], match: true })
    last = start + match[0].length
  }
  if (last < source.length) parts.push({ text: source.slice(last), match: false })
  return parts.length ? parts : [{ text: source, match: false }]
}
