/**
 * Chrome < 111 不认识 color-mix()。构建时在原声明前补一条静态色兜底；
 * 检查脚本用 legacy 模式丢掉原声明，验证旧浏览器的最终形态。
 */

const NAMED = {
  white: [255, 255, 255, 1],
  black: [0, 0, 0, 1],
  red: [255, 0, 0, 1],
  blue: [0, 0, 255, 1],
  transparent: [0, 0, 0, 0],
}

function parseLiteral(text) {
  const value = text.trim().toLowerCase()
  if (NAMED[value]) return NAMED[value]
  const hex = value.startsWith('#') ? value.slice(1) : null
  if (hex) {
    if (/^[0-9a-f]{3,4}$/.test(hex)) {
      const parts = [...hex].map(ch => parseInt(ch + ch, 16))
      return [parts[0], parts[1], parts[2], parts.length === 4 ? parts[3] / 255 : 1]
    }
    if (/^[0-9a-f]{6}([0-9a-f]{2})?$/.test(hex)) {
      return [
        parseInt(hex.slice(0, 2), 16),
        parseInt(hex.slice(2, 4), 16),
        parseInt(hex.slice(4, 6), 16),
        hex.length === 8 ? parseInt(hex.slice(6, 8), 16) / 255 : 1,
      ]
    }
    return null
  }
  const fn = value.match(/^rgba?\(([^)]+)\)$/)
  if (!fn) return null
  const body = fn[1].trim()
  const tokens = body.includes(',') ? body.split(',').map(part => part.trim()) : body.replace(/\//g, ' ').split(/\s+/)
  if (tokens.length < 3) return null
  const channel = token => token.endsWith('%') ? Math.round(parseFloat(token) * 2.55) : parseFloat(token)
  const alpha = tokens[3] === undefined ? 1 : tokens[3].endsWith('%') ? parseFloat(tokens[3]) / 100 : parseFloat(tokens[3])
  const [r, g, b] = tokens.slice(0, 3).map(channel)
  if (![r, g, b, alpha].every(Number.isFinite)) return null
  return [r, g, b, alpha]
}

function splitTopLevel(text, separator) {
  const parts = []
  let depth = 0
  let start = 0
  for (let i = 0; i < text.length; i++) {
    const ch = text[i]
    if (ch === '(') depth++
    else if (ch === ')') depth--
    else if (ch === separator && depth === 0) {
      parts.push(text.slice(start, i))
      start = i + 1
    }
  }
  parts.push(text.slice(start))
  return parts
}

function parseStop(raw) {
  let text = raw.trim()
  const pct = text.match(/\s+([0-9.]+)%\s*$/)
  let value = null
  let unknownPct = false
  if (pct) {
    value = Number(pct[1])
    text = text.slice(0, pct.index).trim()
  } else if (/^var\(/i.test(text)) {
    let depth = 0
    let end = -1
    for (let i = 0; i < text.length; i++) {
      if (text[i] === '(') depth++
      else if (text[i] === ')') { depth--; if (depth === 0) { end = i; break } }
    }
    if (end >= 0 && text.slice(end + 1).trim()) {
      unknownPct = true
      text = text.slice(0, end + 1)
    }
  }
  if (!text) return null
  return { color: text, pct: Number.isFinite(value) ? value : null, literal: parseLiteral(text), unknownPct }
}

function isNeutralLiteral(rgba) {
  if (!rgba) return false
  const [r, g, b] = rgba
  return Math.max(r, g, b) - Math.min(r, g, b) <= 32
}

function formatColor([r, g, b, a]) {
  const round = value => Math.max(0, Math.min(255, Math.round(value)))
  const alpha = Math.max(0, Math.min(1, Number(a ?? 1)))
  if (alpha >= 0.999) return `rgb(${round(r)}, ${round(g)}, ${round(b)})`
  return `rgba(${round(r)}, ${round(g)}, ${round(b)}, ${Number(alpha.toFixed(3))})`
}

function mixFallback(inner) {
  const parts = splitTopLevel(inner, ',')
  if (parts.length !== 3 || !/^in\s+[a-z-]+$/i.test(parts[0].trim())) return null
  const first = parseStop(parts[1])
  const second = parseStop(parts[2])
  if (!first || !second) return null
  if (first.unknownPct || second.unknownPct) {
    const pick = first.unknownPct && !second.unknownPct ? second : first
    return pick.unknownPct ? null : pick.color
  }
  let p1 = first.pct
  let p2 = second.pct
  if (p1 === null && p2 === null) { p1 = 50; p2 = 50 }
  else if (p1 === null) p1 = 100 - p2
  else if (p2 === null) p2 = 100 - p1
  if (p1 < 0 || p2 < 0) return null
  const sum = p1 + p2
  if (sum <= 0) return null
  const alphaScale = sum < 100 ? sum / 100 : 1
  const w1 = p1 / sum
  const w2 = p2 / sum

  const firstLiteral = first.literal
  const secondLiteral = second.literal
  if (firstLiteral && secondLiteral) {
    const alpha = (firstLiteral[3] * w1 + secondLiteral[3] * w2) * alphaScale
    return formatColor([
      firstLiteral[0] * w1 + secondLiteral[0] * w2,
      firstLiteral[1] * w1 + secondLiteral[1] * w2,
      firstLiteral[2] * w1 + secondLiteral[2] * w2,
      alpha,
    ])
  }

  const isTransparent = stop => stop.literal && stop.literal[3] === 0
  if (isTransparent(first) || isTransparent(second)) {
    const other = isTransparent(first) ? second : first
    const otherWeight = isTransparent(first) ? w2 : w1
    if (other.literal) return formatColor([other.literal[0], other.literal[1], other.literal[2], other.literal[3] * otherWeight * alphaScale])
    return formatColor([128, 128, 128, otherWeight * alphaScale])
  }

  if (firstLiteral && !secondLiteral) {
    if (w1 >= 0.6) return first.color
    if (isNeutralLiteral(firstLiteral) && w2 >= 0.2) return second.color
    return w2 > w1 || (w2 === w1) ? second.color : first.color
  }
  if (!firstLiteral && secondLiteral) {
    if (w2 >= 0.6) return second.color
    if (isNeutralLiteral(secondLiteral) && w1 >= 0.2) return first.color
    return w1 > w2 || (w1 === w2) ? first.color : second.color
  }
  return w2 > w1 ? second.color : first.color
}

export function lowerColorMixValue(value) {
  let next = value
  for (let guard = 0; guard < 32 && next.includes('color-mix('); guard++) {
    const start = next.lastIndexOf('color-mix(')
    let depth = 0
    let end = -1
    for (let i = start + 'color-mix('.length - 1; i < next.length; i++) {
      if (next[i] === '(') depth++
      else if (next[i] === ')') {
        depth--
        if (depth === 0) { end = i; break }
      }
    }
    if (end < 0) return null
    const fallback = mixFallback(next.slice(start + 'color-mix('.length, end))
    if (!fallback) return null
    next = next.slice(0, start) + fallback + next.slice(end + 1)
  }
  return next.includes('color-mix(') ? null : next
}

export function colorMixFallback(options = {}) {
  const legacy = Boolean(options.legacy)
  return {
    postcssPlugin: 'zt-color-mix-fallback',
    Once(root, { result }) {
      const isGuarded = decl => {
        for (let node = decl.parent; node; node = node.parent) {
          if (node.type === 'atrule' && node.name.toLowerCase() === 'supports' && /color-mix\s*\(/i.test(node.params)) return true
        }
        return false
      }
      root.walkDecls(decl => {
        if (!decl.value || !decl.value.includes('color-mix(')) return
        if (isGuarded(decl)) return
        if (decl.prop.startsWith('--')) {
          if (legacy) return
          result.warn(`color-mix() in custom property ${decl.prop} needs a static fallback`, { node: decl })
          return
        }
        const fallback = lowerColorMixValue(decl.value)
        if (!fallback) return
        if (legacy) decl.value = fallback
        else decl.cloneBefore({ value: fallback })
      })
    },
  }
}
colorMixFallback.postcss = true

export default colorMixFallback
