import { validatedBiliUrls } from './bilibili-playback-urls.ts'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { stripTypeScriptTypes } from 'node:module'
import { runInNewContext } from 'node:vm'
import { compactTrack, compactQueue, appendQueueState, createShuffleState, getNextIndex, getPrevIndex, commitNextIndex, commitPrevIndex, resolveQueueSelection } from './queue.ts'
import { createFallbackController } from './fallback.ts'
import { createPlaybackDiagnostics } from './playback-diagnostics.ts'
import { createPlaybackSession } from './playback-session.ts'
import { projectNativePlayback } from './android-state.ts'
import { sourceRecoveryPolicy } from './source-recovery-policy.ts'
import {
  armTimeout, clearLoadingTimer, cancelAdvance, scheduleAdvance,
  decideFailureAdvance, failureAdvanceNotice, isStaleSourceError,
} from './playback-failure-guard.ts'
import { trackIdentity, sameTrack, findRestoredTrack } from './track-identity.ts'
import { PLAYBACK, ERROR_MESSAGES, LIMITS, STORAGE_KEYS, QUALITY_ORDER } from '../utils/constants.ts'

class FakeAudio extends EventTarget {
  src = ''
  currentSrc = ''
  currentTime = 0
  duration = 180
  readyState = 3
  paused = true
  error = null
  playResult = null
  canPlayType() { return 'probably' }
  load() {}
  removeAttribute() { this.src = '' }
  pause() { this.paused = true }
  play() { this.paused = false; return this.playResult ?? Promise.resolve() }
}
globalThis.Audio = FakeAudio
const { AudioEngine } = await import('./engine.ts')
const source = await readFile(new URL('../stores/player.svelte.ts', import.meta.url), 'utf8')
// 持久化层被抽到独立模块；把它一起塞进 VM，测试仍然跑真实的读写逻辑
const persistedSource = await readFile(new URL('./persisted-state.ts', import.meta.url), 'utf8')
const resolverSource = await readFile(new URL('./track-playback-resolver.ts', import.meta.url), 'utf8')
const stripModule = text => text
  .replace(/^import(?: type)?[\s\S]*?from ['"][^'"]+['"]\r?\n/gm, '')
  .replace(/^export \{.*\}\r?\n/gm, '')
  .replace(/^export /gm, '')
const script = stripTypeScriptTypes(stripModule(persistedSource) + '\n' + stripModule(resolverSource) + '\n' + source.slice(source.indexOf('class PlayerState'), source.indexOf('/** 全局单例 */')))
const track = id => compactTrack({ id, name: `Song ${id}`, ar: [], al: {}, dt: 180000 })

function deferred() {
  let resolve, reject
  const promise = new Promise((res, rej) => { resolve = res; reject = rej })
  return { promise, resolve, reject }
}
const settle = () => new Promise(resolve => setImmediate(resolve))

function harness() {
  const engine = new AudioEngine()
  const errors = []
  const errorMessages = []
  const notices = []
  const warnings = []
  const storage = new Map()
  const invalidated = []
  const timers = []
  let fillUrls = async (_id, _revision, options) => options.currentUrls
  let lxResolver = async () => null
  let lxSelected = false
  let lxEnabled = true
  let lxReadError = false
  let lxReads = 0
  let identityReads = 0
  let originalResolver = async () => null
  const lxSource = { id: 'lx-source', enabled: true, script: 'source', url: 'https://source.example.com/', allowedHosts: [] }
  let resolveUrls = async (id, _quality, cache) => {
    const urls = cache.get(id) ?? [`https://audio.test/${id}`]
    cache.delete(id)
    return { urls, firstUrlLevel: 'standard', isTrial: false }
  }
  const context = {
    engine, validatedBiliUrls, projectNativePlayback, sourceRecoveryPolicy, trackIdentity: value => { identityReads++; return trackIdentity(value) }, sameTrack, findRestoredTrack, playbackDiagnostics: createPlaybackDiagnostics(), observeNativeDiagnostics: target => target, URL, AbortController, DOMException, createFallbackController, compactTrack, compactQueue, createShuffleState, appendQueueState,
    armTimeout, clearLoadingTimer, cancelAdvance, scheduleAdvance, decideFailureAdvance, failureAdvanceNotice, isStaleSourceError,
    getNextIndex, getPrevIndex, commitNextIndex, commitPrevIndex, resolveQueueSelection,
    PLAYBACK, ERROR_MESSAGES, STORAGE_KEYS, QUALITY_ORDER,
    resolveBoundSource: async () => null,
    isCrossSourceFor: (track, choice) => track?.source === 'bilibili' ? /^netease:[1-9][0-9]{0,18}$/.test(choice) : /^bilibili:BV[0-9A-Za-z]{10}$/.test(choice),
    resolveCrossSource: async () => null,
    setSetting: (key, value) => { storage.set(key, value); return value },
    ERROR_KIND: { TIMEOUT: 'timeout' },
    setTimeout: callback => { timers.push(callback); return timers.length },
    clearTimeout: handle => { timers[handle - 1] = null },
    // 类外的顶层 const 不在 VM 截取的源码段里，按 harness 惯例从 context 注入同一份假计时器
    GUARD_TIMERS: {
      set: (callback, ms) => { void ms; timers.push(callback); return timers.length },
      clear: handle => { timers[handle - 1] = null },
    },
    normalizeImageUrl: value => value,
    abortAllRequests() {}, observeListening() {}, beginListening() {},
    installListeningRecorder: () => () => {},
    initializeListening: async () => {}, dbHistory: { add: async () => {} },
    shouldUseWebMediaSession: () => false, debugLog() {},
    setStorage: (key, value) => storage.set(key, value),
    isTauriRuntime: () => false,
    loadLxSources: () => { lxReads++; if (lxReadError) throw new Error('storage unavailable'); return { selectedId: lxSelected ? 'lx-source' : null, sources: lxSelected ? [lxSource] : [] } },
    isSelectedLxSourceCurrent: source => lxSelected && source === lxSource,
    resolveLxPlayback: (...args) => lxResolver(...args),
    runWebLxSource() {},
    getOriginalPlayableUrls: (...args) => originalResolver(...args),
    LX_TRACK_MISMATCH: '音源重新搜索的结果不包含当前歌曲，已阻止播放其他歌曲',
    toast: { info: message => notices.push(message), warning: message => { notices.push(message); warnings.push(message) } },
    getPlayableUrls: (...args) => resolveUrls(...args),
    fillFallbackUrls: (...args) => fillUrls(...args),
    invalidatePlayableUrl: async (id, url) => { invalidated.push({ id, url }) },
    swallowError() {},
    getLocalPlayableUrl: async () => 'https://audio.test/local',
    getWebDavPlayableUrl: async () => 'https://audio.test/webdav',
    getBooleanSetting: key => key === 'lx_sources_enabled' ? lxEnabled : true,
    getStorage: (key, fallback) => storage.get(key) ?? fallback,
    getStorageJson: (key, fallback) => storage.get(key) ?? fallback,
    replaceQueueState: (queue, queueIndex) => ({ queue, queueIndex }),
    restoreShuffleState: () => createShuffleState(),
  }
  runInNewContext(script + '\nglobalThis.PlayerState = PlayerState', context)
  const session = createPlaybackSession()
  session.begin()
  const player = Object.assign(Object.create(context.PlayerState.prototype), {
    _session: session,
    id: 1, currentTrack: track(1), currentTime: 0, duration: 180,
    queue: [track(1), track(2), track(3)], queueIndex: 0, queueRevision: 0, mode: 'list', preferredLevel: 'standard',
    playing: false, loading: false, _shouldAutoPlay: true, _restoreSeeking: false,
    _advanceLock: false, _consecutivePlayFailures: 0,
    _fallback: createFallbackController([]), _prefetchCache: new Map(), _firstUrlLevel: '', shuffleState: createShuffleState(),
    _authProvider: { isLoggedIn: () => false, checkLoginStatus: async () => true },
    _persistState() {}, _syncTimedMedia() {}, _startLoadingTimeout() {}, _clearLoadingTimer() {},
    _setPlayerError: (...args) => { errors.push(args[0]); errorMessages.push(args[2]); player.error = args[0] },
    _setNoUrlError: () => { errors.push('NoUrl'); player.error = 'NoUrl' },
    _prefetchNextTrack() {}, _fillFallbackInBackground() {},
  })
  return { player, engine, errors, errorMessages, notices, warnings, storage, invalidated, timers, resolveWith: fn => { resolveUrls = fn }, fillWith: fn => { fillUrls = fn }, useLx: fn => { context.window = {}; lxSelected = true; lxResolver = fn }, useOriginal: fn => { originalResolver = fn }, disableLx: () => { lxSelected = false }, setLxEnabled: enabled => { lxEnabled = enabled }, breakLxStorage: () => { context.window = {}; lxReadError = true }, lxReads: () => lxReads, identityReads: () => identityReads }
}

let passed = 0
async function test(name, run) {
  await run()
  passed++
  console.log(`PASS: ${name}`)
}

await test('disabled LX switch uses the normal source even with a selected LX source', async () => {
  const { player, engine, useLx, setLxEnabled } = harness()
  useLx(async () => { throw new Error('disabled LX must not run') })
  setLxEnabled(false)
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(engine.src, 'https://audio.test/1')
})

await test('selected LX source loads the engine without official fallback', async () => {
  const { player, engine, useLx, resolveWith } = harness()
  let officialCalls = 0, fallbackCalls = 0
  resolveWith(async () => { officialCalls++; return { urls: [], firstUrlLevel: '', isTrial: false } })
  player._fillFallbackInBackground = () => { fallbackCalls++ }
  useLx(async song => ({ url: `https://audio.test/lx-${song.sourceId}`, quality: '128k', sourceName: 'LX' }))
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(engine.src, 'https://audio.test/lx-1')
  assert.equal(player._firstUrlLevel, 'lx:128k')
  assert.equal(officialCalls, 0)
  assert.equal(fallbackCalls, 0)
})

await test('selected LX source reuses the initial configuration snapshot', async () => {
  const { player, useLx, lxReads } = harness()
  useLx(async (_song, _level, _runner, options) => {
    assert.equal(options.config.selectedId, 'lx-source')
    return { url: 'https://audio.test/lx', quality: '128k', sourceName: 'LX' }
  })
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(lxReads(), 1)
})

await test('unreadable LX configuration warns once and keeps default playback available', async () => {
  const { player, engine, notices, breakLxStorage } = harness()
  breakLxStorage()
  player.playTrack(player.queue[0], 0)
  await settle()
  player.playTrack(player.queue[1], 1)
  await settle()
  assert.equal(engine.src, 'https://audio.test/2')
  assert.deepEqual(notices, ['音源配置读取失败，新请求将使用默认播放链'])
})

await test('LX identity mismatch tries only the same-ID official fallback', async () => {
  const { player, engine, notices, useLx, useOriginal } = harness()
  let requestedId = null, backgroundCalls = 0
  useLx(async () => { throw new Error('音源重新搜索的结果不包含当前歌曲，已阻止播放其他歌曲') })
  useOriginal(async id => { requestedId = id; return { urls: ['https://audio.test/original'], firstUrlLevel: 'standard', isTrial: false } })
  player._fillFallbackInBackground = () => { backgroundCalls++ }
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(requestedId, 1)
  assert.equal(engine.src, 'https://audio.test/original')
  assert.equal(player._firstUrlLevel, 'lx-original:standard')
  assert.equal(backgroundCalls, 0)
  assert.deepEqual(notices, ['音源未能解析，已切换至网易云'])
})

await test('Bilibili recovery uses another rendition without touching online cache', async () => {
  const { player, engine, invalidated } = harness()
  const first = 'http://biliaudio.localhost/audio/first'
  const second = 'http://biliaudio.localhost/audio/second'
  player._firstUrlLevel = 'bilibili'
  player._fallback.updateUrls([first,second])
  player._fallback.next()
  engine.load(first)
  player._shouldAutoPlay = true
  player._sourceFailed('EngineErrorNoFallback',{src:first,code:4})
  assert.equal(engine.src,second)
  assert.deepEqual(invalidated,[])
  player._sourceFailed('EngineErrorNoFallback',{src:first,code:4})
  assert.equal(engine.src,second,'late error from prior rendition is ignored')
})

await test('Bilibili proxy candidates are validated and bounded', () => {
  const a='http://biliaudio.localhost/audio/a'
  const b='http://biliaudio.localhost/audio/b'
  assert.deepEqual(validatedBiliUrls({url:a,urls:[a,'https://evil.example/audio/x',b]},'http://localhost:1420'),[a,b])
  assert.deepEqual(validatedBiliUrls({url:a},'http://localhost:1420'),[a])
  assert.throws(()=>validatedBiliUrls({url:'https://evil.example/audio/x'},'http://localhost:1420'))
})

await test('a failed new track resolution cannot leave the previous track audible', async () => {
  const { player, engine, resolveWith, errors } = harness()
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(engine.paused, false)
  const pending = deferred()
  resolveWith(() => pending.promise)
  player.playTrack(player.queue[1], 1)
  assert.equal(engine.paused, true, 'old source is paused immediately')
  assert.equal(player.id, 2)
  pending.reject(new Error('B 站响应过大'))
  await settle()
  assert.equal(engine.paused, true)
  assert.equal(player.playing, false)
  assert.equal(player.loading, false)
  assert.deepEqual(errors, ['ResolvePlayableUrlsFailed'])
})

await test('missing LX and official original reports the limitation', async () => {
  const { player, engine, errorMessages, useLx, useOriginal } = harness()
  useLx(async () => { throw new Error('音源重新搜索的结果不包含当前歌曲，已阻止播放其他歌曲') })
  useOriginal(async () => null)
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(engine.src, '')
  assert.deepEqual(errorMessages, ['音源未找到原曲，网易云也未返回可播放地址'])
})

await test('quality fallback labels an official trial correctly', async () => {
  const { player, engine, notices, useLx, useOriginal } = harness()
  useLx(async () => { throw new Error('音源重新搜索的结果不包含当前歌曲，已阻止播放其他歌曲') })
  useOriginal(async () => ({ urls: ['https://audio.test/trial'], firstUrlLevel: 'standard', isTrial: true }))
  engine.load('https://audio.test/old')
  player.playing = true
  await player._reloadCurrentAtPreferredLevel()
  assert.equal(engine.src, 'https://audio.test/trial')
  assert.deepEqual(notices, ['音源未能解析，网易云仅提供试听'])
})

await test('explicit original selection rejects a trial without interrupting the old stream', async () => {
  const { player, engine, useOriginal } = harness()
  engine.load('https://audio.test/old')
  player.playing = true
  useOriginal(async () => ({ urls: ['https://audio.test/trial'], firstUrlLevel: 'standard', isTrial: true }))
  assert.equal(await player.selectAudioSource('netease', 'standard'), false)
  assert.equal(engine.src, 'https://audio.test/old')
})

await test('explicit original selection keeps the queue identity', async () => {
  const { player, engine, useOriginal } = harness()
  engine.load('https://audio.test/old')
  player.playing = true
  player.currentTime = 42
  useOriginal(async id => ({ urls: ['https://audio.test/original-' + id], firstUrlLevel: 'standard', isTrial: false }))
  assert.equal(await player.selectAudioSource('netease', 'standard'), true)
  assert.equal(engine.src, 'https://audio.test/original-1')
  assert.equal(player.id, 1)
  assert.equal(player.queueIndex, 0)
  assert.equal(player.manualAudioSource, 'netease')
  assert.equal(player._restoreSeeking, true)
})

await test('native source choice commits only the current track without replacing its queue', async () => {
  const { player, engine, useOriginal } = harness()
  const requests = []
  engine.switchSource = async request => { requests.push(request) }
  engine.setQueue = async () => { throw new Error('must not replace the native queue') }
  useOriginal(async () => ({ urls: ['https://audio.test/original'], firstUrlLevel: 'standard', isTrial: false }))
  assert.equal(await player.selectAudioSource('netease', 'standard'), true)
  assert.equal(requests.length, 1)
  assert.equal(requests[0].id, '1')
  assert.equal(requests[0].index, 0)
  assert.equal(requests[0].url, 'https://audio.test/original')
  assert.equal(player.queue.length, 3)
  assert.equal(player.id, 1)
  assert.equal(await player.selectAudioSource('auto', 'standard'), true)
  assert.equal(requests[1].choice, 'auto')
  assert.equal(requests[1].url, undefined)
})

await test('native source resolution must not commit after the current track changes', async () => {
  const { player, engine, useOriginal } = harness()
  const pending = deferred()
  let commits = 0
  engine.switchSource = async () => { commits++ }
  useOriginal(() => pending.promise)
  const result = player.selectAudioSource('netease', 'standard')
  player.id = 2
  player.queueIndex = 1
  pending.resolve({ urls: ['https://audio.test/old'], firstUrlLevel: 'standard', isTrial: false })
  assert.equal(await result, false)
  assert.equal(commits, 0)
})

await test('disabling the LX source discards a pending original fallback', async () => {
  const { player, engine, useLx, useOriginal, disableLx } = harness()
  const pending = deferred()
  useLx(async () => { throw new Error('音源重新搜索的结果不包含当前歌曲，已阻止播放其他歌曲') })
  useOriginal(() => pending.promise)
  player.playTrack(player.queue[0], 0)
  await settle()
  disableLx()
  pending.resolve({ urls: ['https://audio.test/stale'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  assert.equal(engine.src, '')
})

await test('switching tracks discards an older original fallback', async () => {
  const { player, engine, useLx, useOriginal } = harness()
  const pending = deferred()
  useLx(async song => {
    if (song.sourceId === 1) throw new Error('音源重新搜索的结果不包含当前歌曲，已阻止播放其他歌曲')
    return { url: 'https://audio.test/new-lx', quality: '128k', sourceName: 'LX' }
  })
  useOriginal(() => pending.promise)
  player.playTrack(player.queue[0], 0)
  await settle()
  player.playTrack(player.queue[1], 1)
  await settle()
  pending.resolve({ urls: ['https://audio.test/old-original'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  assert.equal(engine.src, 'https://audio.test/new-lx')
})

await test('other LX failures retain their error when the original is unavailable', async () => {
  const { player, errors, errorMessages, useLx, useOriginal } = harness()
  let calls = 0
  useLx(async () => { throw new Error('音源接口请求失败') })
  useOriginal(async () => { calls++; return null })
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(calls, 1)
  assert.deepEqual(errors, ['ResolvePlayableUrlsFailed'])
  assert.deepEqual(errorMessages, ['音源接口请求失败；网易云也未返回可播放地址'])
})

await test('an LX network failure can use the same-ID official stream with a notice', async () => {
  const { player, engine, notices, useLx, useOriginal } = harness()
  useLx(async () => { throw new Error('音源接口请求失败') })
  useOriginal(async id => ({ urls: [`https://audio.test/official-${id}`], firstUrlLevel: 'standard', isTrial: false }))
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(engine.src, 'https://audio.test/official-1')
  assert.deepEqual(notices, ['音源未能解析，已切换至网易云'])
})

await test('an aborted LX resolution does not start official fallback', async () => {
  const { player, useLx, useOriginal } = harness()
  let calls = 0
  useLx(async () => { throw new DOMException('cancelled', 'AbortError') })
  useOriginal(async () => { calls++; return null })
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.equal(calls, 0)
})

await test('late LX resolution cannot replace a newer song', async () => {
  const { player, engine, useLx } = harness()
  const old = deferred()
  let oldSignal
  useLx(async (song, _level, _runner, options) => {
    if (song.sourceId === 1) { oldSignal = options.signal; return old.promise }
    return { url: 'https://audio.test/lx-new', quality: '128k', sourceName: 'LX' }
  })
  player.playTrack(player.queue[0], 0)
  await settle()
  assert.ok(oldSignal, 'the first LX request must actually be in flight')
  player.playTrack(player.queue[1], 1)
  await settle()
  old.resolve({ url: 'https://audio.test/lx-old', quality: '128k', sourceName: 'LX' })
  await settle()
  assert.equal(oldSignal.aborted, true)
  assert.equal(engine.src, 'https://audio.test/lx-new')
})

await test('an LX audio failure is reported without requesting other sources', async () => {
  const { player, engine, errors, useLx } = harness()
  useLx(async () => ({ url: 'https://audio.test/lx', quality: '128k', sourceName: 'LX' }))
  player.playTrack(player.queue[0], 0)
  await settle()
  player._sourceFailed('LxAudioFailed', new Error('expired'))
  assert.equal(engine.paused, true)
  assert.deepEqual(errors, ['LxAudioFailed'])
  assert.equal(player.loading, false)
})

await test('late fallback rejection cannot advance a new track', async () => {
  const { player, engine, errors } = harness()
  const oldPlay = deferred()
  engine.audio.playResult = oldPlay.promise
  player._fallback.updateUrls(['https://audio.test/old'])
  player._fallbackNext()
  player._session.begin()
  player._fallback.updateUrls(['https://audio.test/new', 'https://audio.test/new-backup'])
  player._fallback.next()
  engine.load('https://audio.test/new')
  oldPlay.reject(new Error('old playback was interrupted'))
  await settle()
  assert.equal(engine.src, 'https://audio.test/new')
  assert.equal(player._fallback.getState().index, 0)
  assert.deepEqual(errors, [])
})

await test('a delayed engine error from an old source cannot invalidate the new source', async () => {
  const { player, engine, errors, invalidated } = harness()
  player._setupEngineListeners()
  player._fallback.updateUrls(['https://audio.test/new'])
  player._fallback.next()
  engine.load('https://audio.test/new')
  engine._onError({ ...engine.getState(), src: 'https://audio.test/old', code: 2, message: 'Old source failed' })
  assert.deepEqual(player._fallback.getUrls(), ['https://audio.test/new'])
  assert.deepEqual(invalidated, [])
  assert.deepEqual(errors, [])
})

await test('late rejection from a replaced URL does not advance the same session twice', async () => {
  const { player, engine, errors } = harness()
  const oldPlay = deferred()
  engine.audio.playResult = oldPlay.promise
  player._fallback.updateUrls(['https://audio.test/one', 'https://audio.test/two', 'https://audio.test/three'])
  player._fallbackNext()
  engine.audio.playResult = Promise.resolve()
  player._fallbackNext()
  oldPlay.reject(new Error('previous URL failed'))
  await settle()
  assert.equal(engine.src, 'https://audio.test/two')
  assert.deepEqual(errors, [])
})

await test('a current playback failure still tries the next URL', async () => {
  const { player, engine, errors } = harness()
  const currentPlay = deferred()
  engine.audio.playResult = currentPlay.promise
  player._fallback.updateUrls(['https://audio.test/one', 'https://audio.test/two'])
  player._fallbackNext()
  engine.audio.playResult = Promise.resolve()
  currentPlay.reject(new Error('current URL failed'))
  await settle()
  assert.equal(engine.src, 'https://audio.test/two')
  assert.deepEqual(errors, [], 'recoverable source failures stay silent while another candidate is available')
})

await test('late resume rejection cannot mutate the new track', async () => {
  const { player, engine, errors } = harness()
  engine.load('https://audio.test/old')
  player._fallback.updateUrls(['https://audio.test/old'])
  player._fallback.next()
  const oldPlay = deferred()
  engine.audio.playResult = oldPlay.promise
  player.togglePlay()
  player._session.begin()
  player._fallback.updateUrls(['https://audio.test/new', 'https://audio.test/new-backup'])
  player._fallback.next()
  engine.load('https://audio.test/new')
  oldPlay.reject(new Error('old resume failed'))
  await settle()
  assert.equal(engine.src, 'https://audio.test/new')
  assert.deepEqual(errors, [])
})

await test('pausing pending playback does not treat its AbortError as a source failure', async () => {
  const { player, engine, errors } = harness()
  const pendingPlay = deferred()
  engine.audio.playResult = pendingPlay.promise
  player.playTrack(player.queue[0], 0)
  await settle()
  player.togglePlay()
  pendingPlay.reject(new DOMException('play interrupted by pause', 'AbortError'))
  await settle()
  assert.equal(engine.paused, true)
  assert.equal(player.playing, false)
  assert.equal(player._fallback.getState().index, 0)
  assert.deepEqual(errors, [])
})

await test('pausing during URL resolution keeps the new source paused', async () => {
  const { player, engine, errors, resolveWith } = harness()
  const urls = deferred()
  resolveWith(() => urls.promise)
  player.playTrack(player.queue[0], 0)
  player.pause()
  urls.resolve({ urls: ['https://audio.test/one'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  assert.equal(engine.src, 'https://audio.test/one')
  assert.equal(engine.paused, true)
  assert.deepEqual(errors, [])
})

await test('system media play restores playback intent after an explicit pause', async () => {
  const { player, engine } = harness()
  player._setupEngineListeners()
  player._commitProgress = time => { player.currentTime = time }
  player._fallback.updateUrls(['https://audio.test/one'])
  engine.load('https://audio.test/one')
  player._handleMediaButton('pause')
  assert.equal(player._shouldAutoPlay, false)
  player._handleMediaButton('play')
  await settle()
  engine.audio.dispatchEvent(new Event('playing'))
  assert.equal(player._shouldAutoPlay, true)
  assert.equal(player.playing, true)
})

await test('native play errors remain visible even without a frontend URL chain', async () => {
  const { player, engine, errors } = harness()
  engine.native = true
  engine.load('ztmusic://song/1')
  engine.audio.playResult = Promise.reject(new Error('Native playback unavailable'))
  player.togglePlay()
  await settle()
  assert.deepEqual(errors, ['TogglePlayNoUrl'])
})

await test('pausing pending local and WebDAV playback keeps both sources paused', async () => {
  for (const source of ['local', 'webdav']) {
    const { player, engine, errors } = harness()
    const selected = compactTrack({ ...track(1), source })
    const pendingPlay = deferred()
    engine.audio.playResult = pendingPlay.promise
    const pending = source === 'local'
      ? player._playLocalTrack(selected, player._playRequestId)
      : player._playWebDavTrack(selected, player._playRequestId)
    await settle()
    player.pause()
    pendingPlay.reject(new DOMException('play interrupted by pause', 'AbortError'))
    await pending
    assert.equal(engine.paused, true)
    assert.equal(player.playing, false)
    assert.deepEqual(errors, [])
  }
})

await test('late quality-switch rejection does not advance an already replaced URL', async () => {
  const { player, engine, errors, resolveWith } = harness()
  const oldPlay = deferred()
  engine.preloadAudio.playResult = oldPlay.promise
  player.playing = true
  engine.load('https://audio.test/standard')
  resolveWith(async () => ({ urls: ['https://audio.test/lossless', 'https://audio.test/backup', 'https://audio.test/last'], firstUrlLevel: 'lossless', isTrial: false }))
  await player._reloadCurrentAtPreferredLevel()
  engine.audio.playResult = Promise.resolve()
  player._fallbackNext()
  oldPlay.reject(new Error('quality URL already replaced'))
  await settle()
  assert.equal(engine.src, 'https://audio.test/backup')
  assert.deepEqual(errors, [])
})

await test('queue or quality changes invalidate the pending prefetch session', async () => {
  const { player } = harness()
  let pending
  player.queueRevision = 1
  player._prefetchNextTrack = Object.getPrototypeOf(player)._prefetchNextTrack
  player._prefetchManager = { prefetchNextTrackUrl: options => { pending = options; return Promise.resolve() } }
  player._prefetchNextTrack(player._playRequestId)
  assert.equal(pending.isStale(), false)
  player.queueRevision++
  assert.equal(pending.isStale(), true)
  player._prefetchNextTrack(player._playRequestId)
  assert.equal(pending.isStale(), false)
  player.preferredLevel = 'lossless'
  assert.equal(pending.isStale(), true)
})

await test('background queue append preserves current playback, progress and native append semantics', async () => {
  const { player, engine, storage } = harness()
  const commands = []
  engine.load('https://audio.test/1')
  await engine.play()
  engine.seek(42)
  player.currentTime = 42
  player.playing = true
  engine.setQueue = async (_tracks, index, start) => { commands.push({ index, start }) }
  const revision = player.playbackRevision
  assert.equal(player.appendQueue([track(4), track(5)]), 2)
  assert.deepEqual(player.queue.map(item => item.id), [1, 2, 3, 4, 5])
  assert.equal(player.id, 1)
  assert.equal(player.queueIndex, 0)
  assert.equal(player.currentTime, 42)
  assert.equal(engine.currentTime, 42)
  assert.equal(player.playing, true)
  assert.equal(engine.paused, false)
  assert.equal(player.playbackRevision, revision)
  assert.equal(player.queueRevision, 1)
  assert.deepEqual(commands, [{ index: 0, start: false }])
  assert.equal(storage.get(STORAGE_KEYS.PLAYER_QUEUE).length, 5)
})

await test('recent playback appends and plays one track without replacing the queue or duplicating it', async () => {
  const { player } = harness()
  player.playInQueue(track(4))
  assert.deepEqual(player.queue.map(item => item.id), [1, 2, 3, 4])
  assert.equal(player.id, 4)
  assert.equal(player.queueIndex, 3)

  player.playInQueue(track('2'))
  assert.deepEqual(player.queue.map(item => item.id), [1, 2, 3, 4])
  assert.equal(player.id, 2)
  assert.equal(player.queueIndex, 1)
  await settle()
})

await test('recent playback starts an empty queue and preserves a full queue', async () => {
  const { player, warnings } = harness()
  player.queue = []
  player.queueIndex = -1
  player.playInQueue(track(4))
  assert.deepEqual(player.queue.map(item => item.id), [4])
  assert.equal(player.queueIndex, 0)
  assert.equal(player.id, 4)
  await settle()

  player.queue = Array.from({ length: LIMITS.MAX_QUEUE }, (_, i) => track(i + 4))
  const queue = player.queue
  player.playInQueue(track(1))
  assert.equal(player.queue, queue)
  assert.equal(player.id, 4)
  assert.deepEqual(warnings, ['播放队列已满'])
})

await test('next reuses the decoded buffer before prefetching the following track', async () => {
  const { player, engine } = harness()
  const target = 'https://audio.test/2'
  player._prefetchCache.set(2, [target])
  engine.preload(target)
  const bufferedAudio = engine.preloadAudio
  player._prefetchNextTrack = () => engine.preload('https://audio.test/3')
  player.next()
  await settle()
  assert.equal(player.id, 2)
  assert.equal(engine.audio, bufferedAudio)
  assert.equal(engine.src, target)
  assert.equal(engine.preloadedSrc, 'https://audio.test/3')
})

await test('new songs do not inherit fallback seeking or waiting state from the previous song', async () => {
  const { player, engine } = harness()
  player._setupEngineListeners()
  player._commitProgress = time => { player.currentTime = time }
  player.currentTime = 42
  player._restoreSeeking = true
  player._waitingForFill = true
  player._prefetchCache.set(2, ['https://audio.test/2'])
  engine.preload('https://audio.test/2')
  player.next()
  await settle()
  engine.audio.dispatchEvent(new Event('playing'))
  assert.equal(engine.currentTime, 0)
  assert.equal(player.currentTime, 0)
  assert.equal(player._restoreSeeking, false)
  assert.equal(player._waitingForFill, false)
})

await test('direct selection discards a buffer belonging to another track', async () => {
  const { player, engine } = harness()
  engine.preload('https://audio.test/2')
  const wrongBuffer = engine.preloadAudio
  player.playTrack(player.queue[2], 2)
  await settle()
  assert.equal(engine.src, 'https://audio.test/3')
  assert.notEqual(engine.audio, wrongBuffer)
  assert.equal(engine.preloadedSrc, '')
})

await test('late native queue rejection cannot clear the new loading state', async () => {
  const { player, engine, errors } = harness()
  const oldQueue = deferred()
  engine.setQueue = () => oldQueue.promise
  player.playTrack(player.queue[0], 0)
  player._session.begin()
  player.loading = true
  oldQueue.reject(new Error('old queue failed'))
  await settle()
  assert.equal(player.loading, true)
  assert.deepEqual(errors, [])
})

await test('late restore completion leaves a newer loading session intact', async () => {
  const { player, engine, errors, storage, resolveWith } = harness()
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, player.queue)
  storage.set(STORAGE_KEYS.PLAYER_QI, '0')
  const oldResolve = deferred()
  resolveWith(() => oldResolve.promise)
  player.restore()
  player._session.begin()
  player.loading = true
  oldResolve.resolve({ urls: ['https://audio.test/old'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  assert.equal(player.loading, true)
  assert.equal(engine.src, '')
  assert.deepEqual(errors, [])
})

await test('a paused restored source clears an earlier failure once it becomes ready', async () => {
  const { player, engine } = harness()
  player._setupEngineListeners()
  player._commitProgress = time => { player.currentTime = time }
  player._shouldAutoPlay = false
  player.error = 'LoadingTimeout'
  player._fallback.updateUrls(['https://audio.test/restored'])
  player._fallback.next()
  engine.load('https://audio.test/restored')
  engine.audio.dispatchEvent(new Event('canplay'))
  assert.equal(player.error, '')
  assert.equal(player.playing, false)
  assert.equal(engine.paused, true)
})

await test('failed passive preparation stays quiet and the first explicit play fetches fresh URLs', async () => {
  const { player, engine, errors, storage, resolveWith } = harness()
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, player.queue)
  storage.set(STORAGE_KEYS.PLAYER_QI, '0')
  let calls = 0
  resolveWith(async (...args) => {
    calls++
    if (calls === 1) return { urls: [], firstUrlLevel: '', isTrial: false }
    assert.equal(args[6], true, 'explicit retry must bypass an unusable startup cache')
    return { urls: ['https://audio.test/fresh'], firstUrlLevel: 'standard', isTrial: false }
  })
  player.restore()
  await settle()
  assert.deepEqual(errors, [], 'preparing a paused startup track is not failed user playback')
  player.togglePlay()
  await settle()
  assert.equal(engine.src, 'https://audio.test/fresh')
  assert.equal(player.playing, true)
  assert.equal(calls, 2)
})

await test('system media play also retries a failed startup source and repeated play never cancels it', async () => {
  const { player, engine, errors, storage, resolveWith } = harness()
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, player.queue)
  storage.set(STORAGE_KEYS.PLAYER_QI, '0')
  const retry = deferred()
  let calls = 0
  resolveWith(async () => ++calls === 1 ? { urls: [], firstUrlLevel: '', isTrial: false } : retry.promise)
  player.restore()
  await settle()
  player._handleMediaButton('play')
  player._handleMediaButton('play')
  retry.resolve({ urls: ['https://audio.test/fresh'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  assert.equal(engine.src, 'https://audio.test/fresh')
  assert.equal(player.playing, true)
  assert.deepEqual(errors, [])
  assert.equal(calls, 2)
})

// 契约变更（原用例名 'genuine exhaustion after an explicit play still reports failure'）：
// 连着听的场景下 URL 链耗尽不再直接报"没有可用音源"，而是跳下一首 —— 把人晾在无声里才是 bug。
// "仍然要报出来"的语义由下面三个不跳歌的场景分别守住。
await test('URL 链耗尽时自动跳下一首，而不是把用户留在无声里', async () => {
  const { player, errors, notices, timers } = harness()
  let advanced = 0
  player.next = () => { advanced++ }
  player._shouldAutoPlay = true
  player._fallback.updateUrls([])
  player._fallbackNext()
  assert.deepEqual(errors, [])
  assert.equal(player.loading, false)
  assert.equal(player._advanceLock, true)
  assert.equal(player._consecutivePlayFailures, 1)
  assert.match(notices.join('|'), /已自动切到下一首/)
  const pending = timers[timers.length - 1]
  assert.equal(typeof pending, 'function')
  pending()
  assert.equal(advanced, 1)
})

await test('队列只剩这一首时耗尽仍然明确报错（没得可跳）', async () => {
  const { player, errors } = harness()
  player.queue = [track(1)]
  player._shouldAutoPlay = true
  player._fallback.updateUrls([])
  player._fallbackNext()
  assert.deepEqual(errors, ['NoUrl'])
  assert.equal(player._advanceLock, false)
})

await test('单曲循环时不在坏源上原地重播', async () => {
  const { player, errors } = harness()
  player.mode = 'repeat'
  player._shouldAutoPlay = true
  player._fallback.updateUrls([])
  player._fallbackNext()
  assert.deepEqual(errors, ['NoUrl'])
  assert.equal(player._advanceLock, false)
})

await test('连续失败到上限后停止自动跳歌并给出警告', async () => {
  const { player, errors, warnings } = harness()
  player._shouldAutoPlay = true
  player._consecutivePlayFailures = PLAYBACK.MAX_CONSECUTIVE_PLAY_FAILURES
  player._fallback.updateUrls([])
  player._fallbackNext()
  assert.deepEqual(errors, ['NoUrl'])
  assert.equal(warnings.length, 1)
  assert.equal(player._advanceLock, false)
})

await test('候选真正就绪会把连续失败计数归零', async () => {
  const { player, engine } = harness()
  player._setupEngineListeners()
  player._consecutivePlayFailures = 2
  player._shouldAutoPlay = true
  player._fallback.updateUrls(['https://audio.test/ok'])
  player._fallback.next()
  engine.load('https://audio.test/ok')
  engine.audio.dispatchEvent(new Event('canplay'))
  assert.equal(player._consecutivePlayFailures, 0)
})

await test('补链卡住会在 FALLBACK_WAIT_TIMEOUT 后按耗尽收尾，不会永远 loading', async () => {
  const { player, timers } = harness()
  // harness 把两个定时器方法换成了空实现，这里取回真实版本
  player._startFillWaitTimeout = Object.getPrototypeOf(player)._startFillWaitTimeout
  player._clearLoadingTimer = Object.getPrototypeOf(player)._clearLoadingTimer
  player._shouldAutoPlay = false
  player._fallback.updateUrls(['https://audio.test/gone'])
  player._fallback.next()
  player._fallback.setFillPending(true)
  player._fallbackNext()
  assert.equal(player.loading, true)
  assert.equal(player._waitingForFill, true)
  timers[timers.length - 1]()
  assert.equal(player.loading, false)
  assert.equal(player._waitingForFill, false)
})

await test('a stalled startup source falls back quietly to an available fresh URL', async () => {
  const { player, engine, errors, timers } = harness()
  player._startLoadingTimeout = Object.getPrototypeOf(player)._startLoadingTimeout
  player._clearLoadingTimer = Object.getPrototypeOf(player)._clearLoadingTimer
  player._fallback.updateUrls(['https://audio.test/stalled', 'https://audio.test/fresh'])
  player._fallback.next()
  engine.load('https://audio.test/stalled')
  player._shouldAutoPlay = false
  player.loading = true
  player._startLoadingTimeout()
  timers[0]()
  assert.equal(engine.src, 'https://audio.test/fresh')
  assert.equal(engine.paused, true)
  assert.deepEqual(errors, [])
})

await test('URL resolution has its own deadlines; the media loading timer starts after a source is loaded', async () => {
  const { player, engine, storage, resolveWith } = harness()
  player._setupEngineListeners()
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, player.queue)
  storage.set(STORAGE_KEYS.PLAYER_QI, '0')
  const resolving = deferred()
  resolveWith(() => resolving.promise)
  let mediaTimers = 0
  player._startLoadingTimeout = () => { mediaTimers++ }
  player.restore()
  assert.equal(mediaTimers, 0, 'cold URL resolution must not be cut off by the audio buffering timeout')
  resolving.resolve({ urls: ['https://audio.test/restored'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  engine.audio.dispatchEvent(new Event('loadstart'))
  assert.equal(mediaTimers, 1)
})

await test('clicking play during restoration waits for the URL and starts the first source', async () => {
  const { player, engine, errors, storage, resolveWith } = harness()
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, player.queue)
  storage.set(STORAGE_KEYS.PLAYER_QI, '0')
  const resolving = deferred()
  resolveWith(() => resolving.promise)
  const play = engine.play.bind(engine)
  let calls = 0
  engine.play = () => {
    calls++
    return engine.src ? play() : Promise.reject(new DOMException('No source', 'NotSupportedError'))
  }
  player.restore()
  player.togglePlay()
  await settle()
  assert.equal(calls, 0, 'play must not be called with an empty restored source')
  assert.deepEqual(errors, [])
  resolving.resolve({ urls: ['https://audio.test/restored'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  assert.equal(calls, 1)
  assert.equal(engine.paused, false)
  assert.equal(player.playing, true)
})

await test('a second click can cancel queued playback while startup is still resolving', async () => {
  const { player, engine, storage, resolveWith } = harness()
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, player.queue)
  storage.set(STORAGE_KEYS.PLAYER_QI, '0')
  const resolving = deferred()
  resolveWith(() => resolving.promise)
  player.restore()
  player.togglePlay()
  player.togglePlay()
  resolving.resolve({ urls: ['https://audio.test/restored'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  assert.equal(engine.paused, true)
  assert.equal(player._shouldAutoPlay, false)
})

await test('a failed startup URL waits silently and uses the first fresh candidate immediately', async () => {
  const { player, engine, errors, storage, invalidated, resolveWith, fillWith } = harness()
  player._setupEngineListeners()
  player._commitProgress = time => { player.currentTime = time }
  player._fillFallbackInBackground = Object.getPrototypeOf(player)._fillFallbackInBackground
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, player.queue)
  storage.set(STORAGE_KEYS.PLAYER_QI, '0')
  resolveWith(async () => ({ urls: ['https://audio.test/expired'], firstUrlLevel: 'standard', isTrial: false }))
  const filled = deferred()
  let options
  fillWith((_id, _revision, actual) => { options = actual; return filled.promise })
  player.restore()
  await settle()
  engine.audio.dispatchEvent(new Event('error'))
  assert.deepEqual(errors, [], 'recoverable preparation failures must not announce playback failure')
  assert.deepEqual(invalidated, [{ id: 1, url: 'https://audio.test/expired' }])
  options.onUrls(['https://audio.test/fresh'])
  assert.equal(engine.src, 'https://audio.test/fresh', 'fresh URL is used while slower candidates are still pending')
  assert.equal(engine.paused, true, 'startup preparation must not autoplay')
  filled.resolve(['https://audio.test/expired', 'https://audio.test/fresh'])
  await settle()
  assert.equal(player._fallback.getUrls().includes('https://audio.test/expired'), false)
})

await test('manual quality change requests and loads lossless even when standard is available', async () => {
  const { ncm } = await import('../api/client.ts')
  const { dbCache } = await import('../db/cache.ts')
  const { getPlayableUrls } = await import('./url-resolver.ts')
  const original = { songUrl: ncm.songUrl, urlSetEntry: dbCache.urlSetEntry }
  try {
    const requested = []
    ncm.songUrl = async (_id, level) => {
      requested.push(level)
      return { code: 200, data: [{ url: `https://audio.test/${level}`, level }] }
    }
    dbCache.urlSetEntry = async () => null
    const { player, engine, resolveWith } = harness()
    resolveWith(getPlayableUrls)
    engine.load('https://audio.test/standard')
    player.preferredLevel = 'lossless'
    player.playing = true
    player.currentTime = 12
    await player._reloadCurrentAtPreferredLevel()
    assert.deepEqual(requested, ['lossless'])
    assert.equal(engine.src, 'https://audio.test/lossless')
    assert.equal(player._restoreSeeking, true)
  } finally {
    ncm.songUrl = original.songUrl
    dbCache.urlSetEntry = original.urlSetEntry
  }
})

await test('a superseded quality request cannot overwrite the latest persistent cache', async () => {
  const { ncm } = await import('../api/client.ts')
  const { dbCache } = await import('../db/cache.ts')
  const { getPlayableUrls } = await import('./url-resolver.ts')
  const original = { songUrl: ncm.songUrl, urlSetEntry: dbCache.urlSetEntry }
  try {
    const oldStream = deferred()
    const writes = []
    ncm.songUrl = async (_id, level) => level === 'exhigh'
      ? oldStream.promise
      : { data: [{ url: `https://audio.test/${level}`, level }] }
    dbCache.urlSetEntry = async (_id, streams) => { writes.push(...streams.map(stream => stream.url)); return null }
    const { player, engine, resolveWith } = harness()
    resolveWith(getPlayableUrls)
    engine.load('https://audio.test/standard')
    player.preferredLevel = 'exhigh'
    player.playing = true
    const oldReload = player._reloadCurrentAtPreferredLevel()
    await settle()
    player.preferredLevel = 'lossless'
    await player._reloadCurrentAtPreferredLevel()
    oldStream.resolve({ data: [{ url: 'https://audio.test/exhigh', level: 'exhigh' }] })
    await oldReload
    assert.deepEqual(writes, ['https://audio.test/lossless'])
    assert.equal(engine.src, 'https://audio.test/lossless')
  } finally {
    ncm.songUrl = original.songUrl
    dbCache.urlSetEntry = original.urlSetEntry
  }
})

await test('failed desktop candidate leaves original source and selection intact', async () => {
  const { player, engine, useOriginal } = harness()
  engine.load('https://audio.test/old')
  player.manualAudioSource = 'auto'
  player._fallback.updateUrls(['https://audio.test/old'])
  player._fallback.next()
  engine.preloadAudio.readyState = 0
  useOriginal(async () => ({ urls: ['https://audio.test/unavailable'], firstUrlLevel: 'standard', isTrial: false }))
  const attempt = player.selectAudioSource('netease', 'standard')
  await settle()
  assert.equal(engine.src, 'https://audio.test/old')
  engine.preloadAudio.dispatchEvent(new Event('error'))
  assert.equal(await attempt, false)
  assert.equal(engine.src, 'https://audio.test/old')
  assert.equal(player.manualAudioSource, 'auto')
  assert.deepEqual(player._fallback.getUrls(), ['https://audio.test/old'])
})

await test('aborted source probe never swaps active audio', async () => {
  const { engine } = harness()
  engine.load('https://audio.test/old')
  engine.preloadAudio.readyState = 0
  const controller = new AbortController()
  const attempt = engine.prepareSource(['https://audio.test/new'], controller.signal)
  controller.abort()
  assert.equal(await attempt, null)
  assert.equal(engine.src, 'https://audio.test/old')
  assert.equal(engine.preloadedSrc, '')
})

console.log(`Playback sessions: ${passed} behavior checks passed`)


await test('pause then resume of the same URL ignores the earlier play rejection', async () => {
  const { player, engine, errors, invalidated } = harness()
  const old = deferred()
  engine.audio.playResult = old.promise
  player.playTrack(player.queue[0], 0)
  await settle()
  player.pause()
  engine.audio.playResult = Promise.resolve()
  player.play()
  await settle()
  old.reject(new Error('old play interrupted'))
  await settle()
  assert.equal(player.playing, true)
  assert.equal(engine.src, 'https://audio.test/1')
  assert.deepEqual(errors, [])
  assert.deepEqual(invalidated, [])
})

await test('pausing invalidates a scheduled automatic next track', async () => {
  const { player, engine, timers } = harness()
  player._handleEnded(engine.getState())
  const stale = timers[0]
  player.pause()
  stale()
  assert.equal(player.id, 1)
  assert.equal(player.playing, false)
})

await test('a removed current track cannot resume when its URL finally resolves', async () => {
  const { player, engine, resolveWith } = harness()
  const urls = deferred()
  resolveWith(() => urls.promise)
  player.playTrack(player.queue[0], 0)
  player._clearCurrentTrack()
  urls.resolve({ urls: ['https://audio.test/late'], firstUrlLevel: 'standard', isTrial: false })
  await settle()
  assert.equal(player.id, 0)
  assert.equal(engine.src, '')
  assert.equal(player.loading, false)
  assert.equal(engine.paused, true)
})

await test('native buffering retains play intent and compatibility events cannot overwrite snapshot', async () => {
  const { player, engine } = harness()
  engine.native = true
  let accept
  engine.onNativeState = listener => { accept = listener }
  player._setupEngineListeners()
  player._commitProgress = time => { player.currentTime = time }
  const state = { tracks: player.queue, index: 0, duration: 180000, volume: .8, mode: 'list', error: '', playing: false, loading: true, ended: false, playWhenReady: true }
  accept(state)
  assert.equal(player._shouldAutoPlay, true)
  assert.equal(player.loading, true)
  engine._onPlay(engine.getState())
  engine._onCanPlay(engine.getState())
  assert.equal(player.playing, false)
  assert.equal(player.loading, true)
  let pauses = 0
  engine.pause = () => { pauses++ }
  player.play()
  assert.equal(pauses, 0)
  player.togglePlay()
  assert.equal(pauses, 1)
  assert.equal(player._shouldAutoPlay, false)
  accept({ ...state, loading: false, playWhenReady: false })
  assert.equal(player.loading, false)
  assert.equal(player.playing, false)
  accept({ ...state, loading: false, playing: true })
  engine._onPause(engine.getState())
  assert.equal(player.playing, true)
})

await test('local and WebDAV media failures never invalidate the online song cache', async () => {
  for (const source of ['local', 'webdav']) {
    const { player, engine, errors, invalidated } = harness()
    const selected = compactTrack({ ...track(1), source })
    player.playTrack(selected, 0)
    await settle()
    assert.equal(player._firstUrlLevel, source)
    player._sourceFailed('FileMediaError', new Error('file unavailable'))
    assert.deepEqual(invalidated, [])
    assert.deepEqual(errors, ['FileMediaError'])
    assert.equal(engine.paused, true)
    assert.equal(player.loading, false)
  }
})

await test('restoring a cleared online queue still resolves the saved online song', async () => {
  const { player, engine, storage } = harness()
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_IDENTITY, trackIdentity({ id: 1 }))
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, [])
  player.restore()
  await settle()
  assert.equal(engine.src, 'https://audio.test/1')
  assert.equal(engine.paused, true)
})

await test('restoring a file identity never substitutes an online song with the same ID', async () => {
  const { player, engine, storage, resolveWith } = harness()
  const local = compactTrack({ ...track(1), source: 'local' })
  storage.set(STORAGE_KEYS.PLAYER_ID, '1')
  storage.set(STORAGE_KEYS.PLAYER_IDENTITY, trackIdentity(local))
  storage.set(STORAGE_KEYS.PLAYER_QUEUE, [track(1)])
  storage.set(STORAGE_KEYS.PLAYER_QI, '0')
  let calls = 0
  resolveWith(async () => { calls++; return { urls: ['https://audio.test/wrong'], firstUrlLevel: 'standard', isTrial: false } })
  player.restore()
  await settle()
  assert.equal(calls, 0)
  assert.equal(engine.src, '')
  assert.equal(player.loading, false)
  assert.equal(player.currentTrack, null)
})

await test('unchanged native queue snapshots retain queue reference and skip metadata persistence', async () => {
  const { player, engine, identityReads } = harness()
  engine.native = true
  let accept
  engine.onNativeState = listener => { accept = listener }
  player._setupEngineListeners()
  player._commitProgress = time => { player.currentTime = time }
  let writes = 0
  player._persistState = () => { writes++ }
  const state = { tracks: player.queue, queueRevision: 1, index: 0, duration: 180000, volume: .8, mode: 'list', error: '', playing: true, loading: false, ended: false, playWhenReady: true }
  accept(state)
  const queue = player.queue
  const first = player.currentTrack
  const reads = identityReads()
  accept({ ...state, tracks: structuredClone(state.tracks), anchorPosition: 5000 })
  assert.equal(identityReads(), reads, 'unchanged native track skips identity serialization')
  assert.equal(player.queue, queue)
  assert.equal(player.currentTrack, first)
  assert.equal(writes, 1)
  accept({ ...state, index: 1 })
  assert.equal(player.queue, queue)
  assert.equal(player.id, 2)
  assert.equal(writes, 2)
  accept({ ...state, queueRevision: 2, tracks: [track(3)] })
  assert.notEqual(player.queue, queue)
  assert.equal(player.id, 3)
  assert.equal(writes, 3)
  player.queue = [track(2)]
  player.queueRevision++
  accept({ ...state, queueRevision: 2, tracks: [track(3)] })
  assert.equal(player.queue[0].id, 3, 'native state remains authoritative after local queue edit')
})
