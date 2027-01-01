export const LAUNCH_SOUND_KEY = 'ztmusic-launch-sound'

export function isLaunchSoundEnabled(): boolean {
  try {
    return typeof localStorage !== 'undefined' && localStorage.getItem(LAUNCH_SOUND_KEY) === '1'
  } catch {
    return false
  }
}

let audioCtx: AudioContext | null = null

/**
 * 可选启动音效：神乐铃泛音 + 短拨弦。默认关闭，仅在调用方显式启用时创建 AudioContext；
 * 任何失败静默忽略，不阻塞启动流程。
 */
export function playLaunchChime(enabled = false): void {
  if (!enabled || typeof window === 'undefined') return
  try {
    const Ctor = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext
    if (!Ctor) return
    audioCtx ??= new Ctor()
    const ctx = audioCtx
    if (ctx.state === 'suspended') void ctx.resume()
    const now = ctx.currentTime

    const bellFreqs = [1396.91, 2793.83, 4186.01]
    bellFreqs.forEach((freq, idx) => {
      const osc = ctx.createOscillator()
      const gain = ctx.createGain()
      osc.type = idx === 0 ? 'sine' : 'triangle'
      osc.frequency.setValueAtTime(freq, now)
      const peak = idx === 0 ? 0.08 : 0.025 / (idx + 0.5)
      gain.gain.setValueAtTime(0.0001, now)
      gain.gain.exponentialRampToValueAtTime(peak, now + 0.008)
      gain.gain.exponentialRampToValueAtTime(0.0001, now + 0.8 - idx * 0.16)
      osc.connect(gain)
      gain.connect(ctx.destination)
      osc.start(now)
      osc.stop(now + 0.86)
    })

    const pluckTime = now + 0.34
    const pluckOsc = ctx.createOscillator()
    const pluckGain = ctx.createGain()
    pluckOsc.type = 'sine'
    pluckOsc.frequency.setValueAtTime(523.25, pluckTime)
    pluckGain.gain.setValueAtTime(0.0001, pluckTime)
    pluckGain.gain.exponentialRampToValueAtTime(0.06, pluckTime + 0.015)
    pluckGain.gain.exponentialRampToValueAtTime(0.0001, pluckTime + 0.62)
    pluckOsc.connect(pluckGain)
    pluckGain.connect(ctx.destination)
    pluckOsc.start(pluckTime)
    pluckOsc.stop(pluckTime + 0.66)

    window.setTimeout(closeLaunchAudio, 1100)
  } catch {
    // 受限设备 / 自动播放策略下忽略音效错误
  }
}

export function closeLaunchAudio(): void {
  const ctx = audioCtx
  audioCtx = null
  if (!ctx) return
  try { void ctx.close() } catch {}
}
