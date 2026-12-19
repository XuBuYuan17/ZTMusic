import { dbHistory } from '../db/history.ts'

export interface LocalListeningStats {
  trackCount: number
  playCount: number
  totalDuration: number
  durationLabel: string
  activeDays: number
  recentTrackCount: number
  topArtist: string
}

export const EMPTY_LOCAL_LISTENING_STATS = Object.freeze({
  trackCount: 0,
  playCount: 0,
  totalDuration: 0,
  durationLabel: '0 分钟',
  activeDays: 0,
  recentTrackCount: 0,
  topArtist: '暂无记录',
})

type Loose = Record<string, unknown>

function asRecord(value: unknown): Loose {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Loose : {}
}

function positiveInteger(value: unknown, fallback = 0): number {
  const number = Number(value)
  return Number.isFinite(number) && number > 0 ? Math.floor(number) : fallback
}

function artistNames(entry: Loose): string[] {
  const artists = entry.artists || entry.ar || []
  return (Array.isArray(artists) ? artists : [])
    .map((artist) => (typeof artist === 'string' ? artist : asRecord(artist).name))
    .filter((name): name is string => typeof name === 'string' && !!name)
}

function localDateKey(timestamp: number): string {
  const date = new Date(timestamp)
  if (Number.isNaN(date.getTime())) return ''
  return `${date.getFullYear()}-${date.getMonth() + 1}-${date.getDate()}`
}

export function formatListeningDuration(durationMs: number): string {
  const totalMinutes = Math.floor(Math.max(0, Number(durationMs) || 0) / 60_000)
  if (totalMinutes < 60) return `${totalMinutes} 分钟`
  const hours = Math.floor(totalMinutes / 60)
  const minutes = totalMinutes % 60
  return minutes ? `${hours} 小时 ${minutes} 分钟` : `${hours} 小时`
}

export function summarizeLocalListening(history: unknown, now: number = Date.now()): LocalListeningStats {
  const entries = Array.isArray(history) ? history.filter(Boolean) : []
  if (!entries.length) return { ...EMPTY_LOCAL_LISTENING_STATS }

  let playCount = 0
  let totalDuration = 0
  let recentTrackCount = 0
  const activeDays = new Set<string>()
  const artistPlays = new Map<string, number>()
  const recentThreshold = now - 7 * 24 * 60 * 60 * 1000

  for (const rawEntry of entries) {
    const entry = asRecord(rawEntry)
    const plays = positiveInteger(entry.playCount, 1)
    const duration = positiveInteger(entry.duration ?? entry.dt)
    const playedAt = Number(entry.playedAt ?? entry.played_at) || 0
    playCount += plays
    totalDuration += duration * plays
    if (playedAt >= recentThreshold) recentTrackCount += 1
    const day = localDateKey(playedAt)
    if (day) activeDays.add(day)
    for (const name of artistNames(entry)) {
      artistPlays.set(name, (artistPlays.get(name) || 0) + plays)
    }
  }

  const topArtist = [...artistPlays.entries()]
    .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0]?.[0] || '暂无记录'

  return {
    trackCount: entries.length,
    playCount,
    totalDuration,
    durationLabel: formatListeningDuration(totalDuration),
    activeDays: activeDays.size,
    recentTrackCount,
    topArtist,
  }
}

export async function loadLocalListeningStats(): Promise<LocalListeningStats> {
  return summarizeLocalListening(await dbHistory.list())
}

/** 最近 7 天每天的播放条数（含今天，索引 0 最早），首页只用来画迷你柱状图 */
export function weeklyPlayCounts(history: unknown, now: number = Date.now()): number[] {
  const buckets = Array.from({ length: 7 }, () => 0)
  const dayMs = 24 * 60 * 60 * 1000
  const startOfToday = new Date(now)
  startOfToday.setHours(0, 0, 0, 0)
  const todayStart = startOfToday.getTime()
  for (const rawEntry of Array.isArray(history) ? history : []) {
    const entry = asRecord(rawEntry)
    const playedAt = Number(entry.playedAt ?? entry.played_at) || 0
    if (!playedAt) continue
    const dayStart = new Date(playedAt)
    dayStart.setHours(0, 0, 0, 0)
    const daysAgo = Math.round((todayStart - dayStart.getTime()) / dayMs)
    if (daysAgo < 0 || daysAgo > 6) continue
    buckets[6 - daysAgo] = (buckets[6 - daysAgo] ?? 0) + positiveInteger(entry.playCount, 1)
  }
  return buckets
}

export async function loadWeeklyPlayCounts(): Promise<number[]> {
  return weeklyPlayCounts(await dbHistory.list())
}

export interface WeeklyListenDay {
  /** 一 / 二 / 三 / 四 / 五 / 六 / 日 */
  weekday: string
  minutes: number
  plays: number
}

/** 最近 7 天（含今天）每天的聆听分钟数与播放次数，索引 0 最早 */
export function weeklyListenDays(history: unknown, now: number = Date.now()): WeeklyListenDay[] {
  const dayMs = 24 * 60 * 60 * 1000
  const startOfToday = new Date(now)
  startOfToday.setHours(0, 0, 0, 0)
  const todayStart = startOfToday.getTime()
  const buckets = Array.from({ length: 7 }, () => ({ durationMs: 0, plays: 0 }))
  for (const rawEntry of Array.isArray(history) ? history : []) {
    const entry = asRecord(rawEntry)
    const playedAt = Number(entry.playedAt ?? entry.played_at) || 0
    if (!playedAt) continue
    const dayStart = new Date(playedAt)
    dayStart.setHours(0, 0, 0, 0)
    const daysAgo = Math.round((todayStart - dayStart.getTime()) / dayMs)
    if (daysAgo < 0 || daysAgo > 6) continue
    const plays = positiveInteger(entry.playCount, 1)
    const duration = positiveInteger(entry.duration ?? entry.dt)
    const bucket = buckets[6 - daysAgo]
    if (!bucket) continue
    bucket.plays += plays
    bucket.durationMs += duration * plays
  }
  const weekdays = ['日', '一', '二', '三', '四', '五', '六']
  return buckets.map((bucket, index) => {
    const date = new Date(todayStart - (6 - index) * dayMs)
    return {
      weekday: weekdays[date.getDay()] ?? '',
      minutes: Math.floor(bucket.durationMs / 60_000),
      plays: bucket.plays,
    }
  })
}

export async function loadWeeklyListenDays(): Promise<WeeklyListenDay[]> {
  return weeklyListenDays(await dbHistory.list())
}
