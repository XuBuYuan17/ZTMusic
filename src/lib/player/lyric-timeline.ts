import type { DisplayLyricLine } from '../services/lyrics/lyrics-types.ts'

export type LyricNodeKind = 'line' | 'interval'

export interface LyricNode {
  kind: LyricNodeKind
  start: number
  end: number
  focusStart: number
  text: string
  translation: string
  lineIndex: number
}

export interface IntervalState {
  presence: number
  progress: number
}

export const LYRIC_LOOKAHEAD_SECONDS = 0.12
export const LYRIC_INTRO_SECONDS = 6
export const LYRIC_GAP_SECONDS = 7
export const LYRIC_COUNTDOWN_SECONDS = 3.2
export const LYRIC_RETRACT_SECONDS = 0.6
export const LYRIC_LINE_HOLD_SECONDS = 1.8

const META_LINE = /^(?:作词|作曲|编曲|词|曲|制作人|监制|混音|母带|录音|和声|配唱|吉他|贝斯|鼓|键盘|弦乐|出品|发行|OP|SP|Producer|Composer|Lyricist|Arranger|Mixing|Mastering|Recording|Vocals|Backing Vocals|Written by)\s*[:：]/i

export function isMetadataLine(text: string): boolean {
  return META_LINE.test(text.trim())
}

function clamp01(value: number): number {
  return Number.isFinite(value) ? Math.max(0, Math.min(1, value)) : 0
}

/** Build pure line-level nodes; timing decisions use real timestamps only, never word data. */
export function buildLyricNodes(lines: readonly DisplayLyricLine[]): LyricNode[] {
  const effective: Array<{ time: number; text: string; translation: string; index: number }> = []
  lines.forEach((line, index) => {
    const time = Number(line.time)
    const text = String(line.text ?? '').trim()
    if (!Number.isFinite(time) || time < 0 || !text || isMetadataLine(text)) return
    effective.push({ time, text, translation: String(line.translation ?? '').trim(), index })
  })
  effective.sort((a, b) => a.time - b.time)

  const nodes: LyricNode[] = []
  let previousTime: number | null = null
  for (const line of effective) {
    if (previousTime === null) {
      if (line.time >= LYRIC_INTRO_SECONDS) {
        const start = Math.max(0, line.time - LYRIC_COUNTDOWN_SECONDS)
        nodes.push({ kind: 'interval', start, end: line.time, focusStart: start, text: '', translation: '', lineIndex: -1 })
      }
    } else {
      const gap = line.time - previousTime
      if (gap >= LYRIC_GAP_SECONDS) {
        const start = Math.max(previousTime + LYRIC_LINE_HOLD_SECONDS, line.time - LYRIC_COUNTDOWN_SECONDS)
        if (line.time - start > LYRIC_RETRACT_SECONDS) {
          nodes.push({ kind: 'interval', start, end: line.time, focusStart: start, text: '', translation: '', lineIndex: -1 })
        }
      }
    }
    nodes.push({
      kind: 'line',
      start: line.time,
      end: line.time + 8,
      focusStart: line.time,
      text: line.text,
      translation: line.translation,
      lineIndex: line.index,
    })
    previousTime = line.time
  }

  for (let i = 0; i < nodes.length; i++) {
    const node = nodes[i]!
    const next = nodes[i + 1]
    if (node.kind === 'line') node.end = next ? next.start : node.start + 8
    if (node.kind === 'interval') node.focusStart = node.start
    else if (i > 0 && nodes[i - 1]!.kind === 'interval') node.focusStart = Math.max(0, node.start - LYRIC_RETRACT_SECONDS)
  }
  return nodes
}

export function findActiveNodeIndex(nodes: readonly LyricNode[], seconds: number): number {
  if (!nodes.length) return -1
  if (!Number.isFinite(seconds)) return 0
  let low = 0
  let high = nodes.length - 1
  let found = -1
  while (low <= high) {
    const mid = (low + high) >> 1
    if (nodes[mid]!.focusStart <= seconds) {
      found = mid
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  return found
}

/** Progress through the expanded window and a separate 0..1 retract presence for the last 600ms. */
export function intervalState(node: LyricNode, seconds: number): IntervalState {
  if (node.kind !== 'interval' || !Number.isFinite(seconds)) return { presence: 0, progress: 0 }
  if (seconds < node.start || seconds >= node.end) return { presence: 0, progress: 0 }
  const retractStart = Math.max(node.start, node.end - LYRIC_RETRACT_SECONDS)
  const presence = seconds < retractStart ? 1 : clamp01(1 - (seconds - retractStart) / LYRIC_RETRACT_SECONDS)
  const progress = clamp01((seconds - node.start) / Math.max(0.001, retractStart - node.start))
  return { presence, progress }
}

export function intervalTargetExpanded(node: LyricNode, seconds: number): boolean {
  if (node.kind !== 'interval' || !Number.isFinite(seconds)) return false
  return seconds >= node.start && seconds < node.end - LYRIC_RETRACT_SECONDS
}
