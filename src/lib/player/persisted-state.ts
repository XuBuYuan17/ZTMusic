/**
 * 播放器状态的持久化层。
 *
 * localStorage 里那组 PLAYER_* 键的读写全部集中在这里：键名、脏数据清洗、
 * 队列还原策略（compact / 窗口化）都只在这一处决定，store 只管把内存状态递进来。
 */
import { getStorage, getStorageJson, removeStorage, setStorage } from '../utils/storage.ts'
import { STORAGE_KEYS } from '../utils/constants.ts'
import { replaceQueueState, restoreShuffleState, type CompactTrack, type ShuffleState } from './queue.ts'
import type { SongId } from '../types/music.ts'

export interface PersistedSession {
  trackId: SongId
  identity: string | null
  queue: CompactTrack[]
  queueIndex: number
  shuffleState: ShuffleState
  time: number
  title: string
  artist: string
  cover: string
  duration: number
}

export interface NowPlayingSnapshot {
  id: SongId
  identity?: string | null
  title: string
  artist: string
  cover: string
  duration: number
}

function parseStoredTrackId(value: unknown): SongId {
  const raw = String(value || '')
  if (raw.startsWith('local:') || raw.startsWith('webdav:') || /^BV[0-9A-Za-z]{10}$/.test(raw)) return raw
  if (!/^[0-9]+$/.test(raw)) return 0
  const number = Number(raw)
  return Number.isSafeInteger(number) ? number : raw
}

/** 读回上次退出时的会话；没有可恢复的曲目时返回 null */
export function readPersistedSession({ includeQueue = true }: { includeQueue?: boolean } = {}): PersistedSession | null {
  const trackId = parseStoredTrackId(getStorage(STORAGE_KEYS.PLAYER_ID, '0'))
  if (!trackId) return null
  // Android 的权威队列来自 Media3：调用方传 includeQueue=false，避免第二次解析整条 WebView 队列
  const { queue, queueIndex } = includeQueue
    ? replaceQueueState(
      getStorageJson(STORAGE_KEYS.PLAYER_QUEUE, []),
      parseInt(getStorage(STORAGE_KEYS.PLAYER_QI, '-1')),
    )
    : { queue: [], queueIndex: -1 }
  return {
    trackId,
    identity: getStorage(STORAGE_KEYS.PLAYER_IDENTITY, '') || null,
    queue,
    queueIndex,
    shuffleState: includeQueue
      ? restoreShuffleState(getStorageJson(STORAGE_KEYS.PLAYER_SHUFFLE, null), queue.length, queueIndex)
      : restoreShuffleState(null, 0, -1),
    time: parseFloat(getStorage(STORAGE_KEYS.PLAYER_TIME, '0')) || 0,
    title: getStorage(STORAGE_KEYS.PLAYER_TITLE, ''),
    artist: getStorage(STORAGE_KEYS.PLAYER_ARTIST, ''),
    cover: getStorage(STORAGE_KEYS.PLAYER_COVER, ''),
    duration: parseInt(getStorage(STORAGE_KEYS.PLAYER_DURATION, '0')) || 0,
  }
}

/** 记住「当前这首」，用于下次启动恢复 */
export function writePersistedNowPlaying(track: NowPlayingSnapshot, queueIndex: number): void {
  setStorage(STORAGE_KEYS.PLAYER_ID, track.id)
  setStorage(STORAGE_KEYS.PLAYER_IDENTITY, track.identity ?? '')
  setStorage(STORAGE_KEYS.PLAYER_TITLE, track.title)
  setStorage(STORAGE_KEYS.PLAYER_ARTIST, track.artist)
  setStorage(STORAGE_KEYS.PLAYER_COVER, track.cover)
  setStorage(STORAGE_KEYS.PLAYER_DURATION, track.duration)
  setStorage(STORAGE_KEYS.PLAYER_QI, queueIndex)
}

/** 队列变更后落盘；clearStorage 用于清空队列 */
export function writePersistedQueue(
  queue: readonly CompactTrack[],
  queueIndex: number,
  shuffleState: ShuffleState,
  { clearStorage = false }: { clearStorage?: boolean } = {},
): void {
  if (clearStorage) {
    removeStorage(STORAGE_KEYS.PLAYER_QUEUE)
    removeStorage(STORAGE_KEYS.PLAYER_QI)
    removeStorage(STORAGE_KEYS.PLAYER_SHUFFLE)
    return
  }
  setStorage(STORAGE_KEYS.PLAYER_QUEUE, queue)
  setStorage(STORAGE_KEYS.PLAYER_QI, queueIndex)
  setStorage(STORAGE_KEYS.PLAYER_SHUFFLE, shuffleState)
}

export function writePersistedTime(time: number): void {
  setStorage(STORAGE_KEYS.PLAYER_TIME, time)
}

export function writePersistedShuffle(shuffleState: ShuffleState): void {
  setStorage(STORAGE_KEYS.PLAYER_SHUFFLE, shuffleState)
}

/** 退出/切后台时保存完整会话 */
export function writePersistedSession(queue: readonly CompactTrack[], queueIndex: number, shuffleState: ShuffleState, time: number): void {
  writePersistedQueue(queue, queueIndex, shuffleState)
  writePersistedTime(time)
}
