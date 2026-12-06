import assert from 'node:assert/strict'
import { formatListeningDuration, summarizeLocalListening, weeklyPlayCounts } from './listening-stats.ts'

const now = new Date('2026-08-19T12:00:00+08:00').getTime()
const stats = summarizeLocalListening([
  {
    id: 1,
    artists: [{ name: '甲' }],
    duration: 180_000,
    playedAt: now,
    playCount: 3,
  },
  {
    id: 2,
    artists: [{ name: '乙' }, { name: '甲' }],
    duration: 240_000,
    playedAt: now - 8 * 24 * 60 * 60 * 1000,
  },
], now)

assert.equal(stats.trackCount, 2)
assert.equal(stats.playCount, 4)
assert.equal(stats.totalDuration, 780_000)
assert.equal(stats.durationLabel, '13 分钟')
assert.equal(stats.activeDays, 2)
assert.equal(stats.recentTrackCount, 1)
assert.equal(stats.topArtist, '甲')
assert.equal(formatListeningDuration(3_900_000), '1 小时 5 分钟')
assert.deepEqual(summarizeLocalListening(null), {
  trackCount: 0,
  playCount: 0,
  totalDuration: 0,
  durationLabel: '0 分钟',
  activeDays: 0,
  recentTrackCount: 0,
  topArtist: '暂无记录',
})

const week = weeklyPlayCounts([
  { id: 1, playedAt: now, playCount: 2 },
  { id: 2, playedAt: now - 6 * 24 * 60 * 60 * 1000, playCount: 5 },
  { id: 3, playedAt: now - 30 * 24 * 60 * 60 * 1000, playCount: 9 },
], now)
assert.equal(week.length, 7, 'seven buckets including today')
assert.equal(week[6], 2, 'today lands in the last bucket')
assert.equal(week[0], 5, 'six days ago lands in the first bucket')
assert.equal(week.reduce((sum, n) => sum + n, 0), 7, 'older plays stay out of the week')

console.log('local listening stats: 12 assertions passed')
