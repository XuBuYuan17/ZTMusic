/**
 * 播放器持久化层自检：键名、脏数据清洗、清空语义。
 * Run: node src/lib/player/persisted-state.test.ts
 * Status code: 0 = pass, 1 = fail.
 */
import assert from 'node:assert/strict'

const store = new Map<string, string>()
Object.defineProperty(globalThis, 'localStorage', {
  configurable: true,
  value: {
    get length() { return store.size },
    key: (index: number) => [...store.keys()][index] ?? null,
    getItem: (key: string) => store.get(key) ?? null,
    setItem: (key: string, value: string) => { store.set(key, value) },
    removeItem: (key: string) => { store.delete(key) },
    clear: () => { store.clear() },
  },
})

const { readPersistedSession, writePersistedNowPlaying, writePersistedQueue, writePersistedSession, writePersistedTime } = await import('./persisted-state.ts')
const { createShuffleState, compactQueue } = await import('./queue.ts')
const { STORAGE_KEYS } = await import('../utils/constants.ts')
export {}

let passed = 0
let failed = 0
function check(name: string, run: () => void) {
  try {
    run()
    passed++
  } catch (error) {
    failed++
    console.error(`FAIL ${name}: ${error instanceof Error ? error.message : String(error)}`)
  }
}

const track = { id: 42 as const, providerId: 'netease', sourceId: '42', name: '晴天', artists: '周杰伦', album: '叶惠美', coverUrl: '', durationMs: 269000 }
const queue = compactQueue([track])

check('没有存档时返回 null', () => {
  store.clear()
  assert.equal(readPersistedSession(), null)
})

check('曲目与队列能原样读回', () => {
  store.clear()
  writePersistedNowPlaying({ id: 42, title: '晴天', artist: '周杰伦', cover: 'https://cdn/cover.jpg', duration: 269000 }, 0)
  writePersistedQueue(queue, 0, createShuffleState())
  writePersistedTime(65.5)
  const saved = readPersistedSession()
  assert.ok(saved, '应当能恢复')
  assert.equal(saved.trackId, 42)
  assert.equal(saved.title, '晴天')
  assert.equal(saved.duration, 269000)
  assert.equal(saved.time, 65.5)
  assert.equal(saved.queue.length, 1)
  assert.equal(saved.queue[0]?.id, 42)
  assert.equal(saved.queueIndex, 0)
})

check('本地曲目的字符串 id 不会被数字化成 0', () => {
  store.clear()
  writePersistedNowPlaying({ id: 'local:abc', title: 'demo', artist: '', cover: '', duration: 0 }, 0)
  assert.equal(readPersistedSession()?.trackId, 'local:abc')
})

check('B 站 BV 曲目 ID 能原样恢复', () => {
  store.clear()
  writePersistedNowPlaying({ id: 'BV1xx411c7mD', title: 'demo', artist: '', cover: '', duration: 0 }, 0)
  assert.equal(readPersistedSession()?.trackId, 'BV1xx411c7mD')
})

check('清空队列会同时清掉队列/进度/随机态', () => {
  store.clear()
  writePersistedNowPlaying({ id: 7, title: 'x', artist: '', cover: '', duration: 0 }, 0)
  writePersistedQueue(queue, 0, createShuffleState())
  writePersistedQueue([], -1, createShuffleState(), { clearStorage: true })
  assert.equal(store.has(STORAGE_KEYS.PLAYER_QUEUE), false)
  assert.equal(store.has(STORAGE_KEYS.PLAYER_QI), false)
  assert.equal(store.has(STORAGE_KEYS.PLAYER_SHUFFLE), false)
  // 曲目本身仍在，恢复时会走「找不到音源」的既有兜底
  assert.equal(readPersistedSession()?.trackId, 7)
})

check('队列数据损坏时按空队列处理，不抛错', () => {
  store.clear()
  writePersistedNowPlaying({ id: 9, title: 'y', artist: '', cover: '', duration: 0 }, 0)
  store.set(STORAGE_KEYS.PLAYER_QUEUE, '{"not":"an array"}')
  const saved = readPersistedSession()
  assert.ok(saved)
  assert.equal(saved.queue.length, 0)
  assert.equal(saved.queueIndex, -1)
})

check('保存完整会话会一并写入进度', () => {
  store.clear()
  // save() 的真实顺序：先记住当前曲目，再写队列与进度
  writePersistedNowPlaying({ id: 42, title: '晴天', artist: '周杰伦', cover: '', duration: 269000 }, 0)
  writePersistedSession(queue, 0, createShuffleState(), 12)
  assert.equal(store.get(STORAGE_KEYS.PLAYER_TIME), '12')
  assert.equal(readPersistedSession()?.time, 12)
})
check('unsafe integer IDs and source identity survive persistence', () => {
  store.clear()
  const id = '9007199254740993', identity = JSON.stringify(['online', id])
  writePersistedNowPlaying({ id, identity, title: 'x', artist: '', cover: '', duration: 0 }, 0)
  assert.equal(readPersistedSession()?.trackId, id)
  assert.equal(readPersistedSession()?.identity, identity)
  writePersistedNowPlaying({ id: 42, title: 'x', artist: '', cover: '', duration: 0 }, 0)
  assert.equal(readPersistedSession()?.identity, null)
})
console.log(`\npersisted state: ${passed} passed, ${failed} failed`)
process.exitCode = failed ? 1 : 0
