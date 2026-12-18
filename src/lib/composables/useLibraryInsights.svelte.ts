import { auth } from '../stores/auth.svelte.ts'
import { ncm } from '../api/client.ts'
import { loadLocalRecentTracks } from '../services/home.ts'
import { loadDailyHistoryDatesData, loadDailyHistoryDetailData } from '../services/dailyHistory.ts'
import { cloudCapacityLabel, cloudSummary } from '../services/cloud-disk.ts'
import {
  EMPTY_LOCAL_LISTENING_STATS,
  loadLocalListeningStats,
  loadWeeklyListenDays,
  weeklyListenDays,
  type LocalListeningStats,
  type WeeklyListenDay,
} from '../services/listening-stats.ts'
import { toSongRows, type SongRowData } from '../components/song-row.ts'
import type { SongId } from '../types/music.ts'

export interface DailySlot { date: string; label: string; has: boolean }

let recentRowsCache: SongRowData[] = []

function rec(value: unknown): Record<string, unknown> | null {
  return typeof value === 'object' && value !== null && !Array.isArray(value) ? value as Record<string, unknown> : null
}

function formatDateKey(date: Date): string {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`
}

export function createLibraryInsights() {
  const initial = { ...EMPTY_LOCAL_LISTENING_STATS }
  let dailyDates = $state<string[]>([])
  let dailyCounts = $state<Record<string, number>>({})
  let dailySelectedDate = $state('')
  let dailyLoadingDate = $state('')
  let listenStats = $state<LocalListeningStats>(initial)
  let weekly = $state<WeeklyListenDay[]>(weeklyListenDays([]))
  let statsSelectedDay = $state(6)
  let recentRows = $state<SongRowData[]>(recentRowsCache)
  let cloudCount = $state<number | null>(null)
  let cloudUsedBytes = $state(0)
  let cloudTotalBytes = $state(0)
  let cloudLatest = $state<{ name: string; quality: string } | null>(null)

  const dailySlots = $derived.by<DailySlot[]>(() => {
    const today = new Date()
    today.setHours(0, 0, 0, 0)
    const latest = dailyDates[0] ? new Date(`${dailyDates[0]}T00:00:00`) : null
    const end = latest && latest.getTime() > today.getTime() ? latest : today
    const available = new Set(dailyDates)
    const todayKey = formatDateKey(today)
    return Array.from({ length: 7 }, (_, offset) => {
      const date = new Date(end.getTime() - (6 - offset) * 86_400_000)
      const key = formatDateKey(date)
      return { date: key, label: key === todayKey ? '今天' : `${date.getMonth() + 1}/${date.getDate()}`, has: available.has(key) }
    })
  })
  const dailySelectedSlot = $derived(dailySlots.find(slot => slot.date === dailySelectedDate) ?? null)
  const dailySelectedCount = $derived(dailySelectedDate ? dailyCounts[dailySelectedDate] : undefined)
  const dailyLoading = $derived(!!dailySelectedDate && dailyLoadingDate === dailySelectedDate)
  const weeklyBars = $derived.by(() => {
    const max = Math.max(1, ...weekly.map(day => day.minutes))
    return weekly.map(day => Math.max(6, Math.round((day.minutes / max) * 100)))
  })
  const weekPlayTotal = $derived(weekly.reduce((sum, day) => sum + day.plays, 0))
  const statsSelected = $derived(weekly[statsSelectedDay] ?? weekly[weekly.length - 1] ?? { weekday: '', minutes: 0, plays: 0 })
  const statsParts = $derived.by(() => {
    const totalMs = Math.max(0, Number(listenStats.totalDuration) || 0)
    if (totalMs >= 3_600_000) {
      const hours = totalMs / 3_600_000
      const value = hours >= 10 ? String(Math.floor(hours)) : String(Math.round(hours * 10) / 10)
      return { value, unit: '小时' }
    }
    return { value: String(Math.floor(totalMs / 60_000)), unit: '分钟' }
  })
  const cloudCapacity = $derived(cloudCapacityLabel(cloudUsedBytes, cloudTotalBytes))
  const cloudProgress = $derived(cloudTotalBytes > 0 ? Math.max(2, Math.min(100, Math.round(cloudUsedBytes / cloudTotalBytes * 100))) : 0)

  async function loadDailyCount(date: string): Promise<void> {
    if (!date || dailyCounts[date] !== undefined) return
    dailyLoadingDate = date
    try {
      const songs = await loadDailyHistoryDetailData(ncm as never, date)
      dailyCounts = { ...dailyCounts, [date]: songs.length }
    } catch {
      // 数量读取失败时保留「点下方切换」提示，不编造曲目数
    } finally {
      if (dailyLoadingDate === date) dailyLoadingDate = ''
    }
  }

  function selectDaily(date: string): void {
    const slot = dailySlots.find(item => item.date === date)
    if (!slot?.has) return
    dailySelectedDate = date
    void loadDailyCount(date)
  }

  function clearCloud(): void {
    cloudCount = null
    cloudUsedBytes = 0
    cloudTotalBytes = 0
    cloudLatest = null
  }

  let requestVersion = 0

  async function loadInsights(): Promise<void> {
    const version = ++requestVersion
    try {
      const dates = await loadDailyHistoryDatesData(ncm as never)
      if (version !== requestVersion) return
      const list = [...new Set(dates.map(item => String((item as { date?: unknown }).date ?? '')).filter(Boolean))]
        .sort()
        .reverse()
      dailyDates = list
      const first = list[0] ?? ''
      if (!first) dailySelectedDate = ''
      else if (!dailySelectedDate || !list.includes(dailySelectedDate)) dailySelectedDate = first
      if (dailySelectedDate) void loadDailyCount(dailySelectedDate)
    } catch {
      if (version !== requestVersion) return
      dailyDates = []
      dailySelectedDate = ''
    }
    if (auth.user?.userId) {
      try {
        const summary = cloudSummary(await ncm.userCloud(8, 0))
        if (version !== requestVersion) return
        cloudCount = summary.count
        cloudUsedBytes = summary.usedBytes
        cloudTotalBytes = summary.totalBytes
        cloudLatest = summary.latest
      } catch {
        if (version !== requestVersion) return
        clearCloud()
      }
    } else {
      clearCloud()
    }
    try {
      const [stats, days] = await Promise.all([loadLocalListeningStats(), loadWeeklyListenDays()])
      if (version !== requestVersion) return
      listenStats = stats
      weekly = days
    } catch {
      if (version !== requestVersion) return
      listenStats = { ...EMPTY_LOCAL_LISTENING_STATS }
      weekly = weeklyListenDays([])
    }
    try {
      const tracks = await loadLocalRecentTracks(8)
      if (version !== requestVersion) return
      const onlineIds = tracks
        .filter(track => {
          const source = (track as { source?: unknown }).source
          return source === undefined || source === '' || source === 'online'
        })
        .map(track => track.id)
        .filter((id): id is SongId => (typeof id === 'number' || typeof id === 'string') && String(id) !== '')
      if (onlineIds.length) {
        try {
          const detail = await ncm.songDetail(onlineIds)
          if (version !== requestVersion) return
          const r = rec(detail)
          const songs = Array.isArray(r?.songs) ? r.songs : []
          const byId = new Map<string, Record<string, unknown>>()
          for (const item of songs) {
            const meta = rec(item)
            if (meta && meta.id != null) byId.set(String(meta.id), meta)
          }
          for (const track of tracks) {
            const meta = byId.get(String(track.id))
            if (!meta) continue
            const target = track as Record<string, unknown>
            target.h = meta.h
            target.sq = meta.sq
            target.hr = meta.hr
          }
        } catch {
          // 拿不到音质元数据就不展示音质标
        }
      }
      recentRows = toSongRows(tracks)
      recentRowsCache = recentRows
    } catch {
      if (version !== requestVersion) return
      recentRows = []
    }
  }

  return {
    get dailyDates() { return dailyDates },
    get dailySlots() { return dailySlots },
    get dailySelectedDate() { return dailySelectedDate },
    get dailySelectedSlot() { return dailySelectedSlot },
    get dailySelectedCount() { return dailySelectedCount },
    get dailyLoading() { return dailyLoading },
    get weekly() { return weekly },
    get weeklyBars() { return weeklyBars },
    get weekPlayTotal() { return weekPlayTotal },
    get statsSelectedDay() { return statsSelectedDay },
    set statsSelectedDay(value: number) { statsSelectedDay = value },
    get statsSelected() { return statsSelected },
    get statsParts() { return statsParts },
    get recentRows() { return recentRows },
    get cloudCount() { return cloudCount },
    get cloudLatest() { return cloudLatest },
    get cloudCapacity() { return cloudCapacity },
    get cloudProgress() { return cloudProgress },
    loadInsights,
    selectDaily,
  }
}
