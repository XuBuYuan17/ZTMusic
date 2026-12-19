import { ncm } from '../api/client.ts'
import { API_SESSION_CHANGE } from '../api/session.ts'
import { biliCall, biliPreviewAvailable } from '../player/bilibili-transport.ts'
import { notifyBiliLibraryChange } from '../player/bilibili-library.ts'

let neteaseLatency = $state<number | null>(null)
let neteaseState = $state<'idle' | 'checking' | 'ok' | 'error'>('idle')
let biliConnected = $state<boolean | null>(null)
let biliChecking = $state(false)
let lastSyncedAt = $state(0)
let pending: Promise<void> | null = null

async function measureNetease(): Promise<void> {
  neteaseState = 'checking'
  const started = typeof performance !== 'undefined' ? performance.now() : Date.now()
  try {
    await ncm.loginStatus()
    neteaseLatency = Math.max(1, Math.round((typeof performance !== 'undefined' ? performance.now() : Date.now()) - started))
    neteaseState = 'ok'
  } catch {
    neteaseLatency = null
    neteaseState = 'error'
  }
}

async function checkBili(): Promise<void> {
  if (!biliPreviewAvailable()) { biliConnected = false; return }
  biliChecking = true
  try {
    const session = await biliCall<{ status: string }>('bili_session')
    biliConnected = session.status === 'success'
  } catch {
    biliConnected = false
  } finally {
    biliChecking = false
  }
}

export const sourceStatus = {
  get neteaseLatency() { return neteaseLatency },
  get neteaseState() { return neteaseState },
  get biliConnected() { return biliConnected },
  get biliChecking() { return biliChecking },
  get lastSyncedAt() { return lastSyncedAt },
  get lastSyncLabel(): string {
    if (!lastSyncedAt) return '未同步'
    const seconds = Math.max(0, Math.round((Date.now() - lastSyncedAt) / 1000))
    if (seconds < 60) return '刚刚同步'
    const minutes = Math.floor(seconds / 60)
    if (minutes < 60) return `${minutes} 分钟前`
    return `${Math.floor(minutes / 60)} 小时前`
  },
  setBiliConnected(value: boolean | null): void {
    biliConnected = value
  },
  async refresh(): Promise<void> {
    if (pending) return pending
    pending = (async () => {
      await Promise.all([measureNetease(), checkBili()])
      lastSyncedAt = Date.now()
    })().finally(() => { pending = null })
    return pending
  },
  async disconnectBili(): Promise<boolean> {
    if (!biliPreviewAvailable()) return false
    try {
      await biliCall('bili_logout')
      biliConnected = false
      notifyBiliLibraryChange()
      return true
    } catch {
      return false
    }
  },
}

if (typeof window !== 'undefined') {
  window.addEventListener(API_SESSION_CHANGE, () => { void sourceStatus.refresh() })
}
