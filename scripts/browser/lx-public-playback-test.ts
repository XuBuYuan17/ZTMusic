import { downloadLxScript, initializeWebLxSource, runWebLxSource, validateLxNetworkUrl } from '../../src/lib/player/lx-web-runtime.ts'
import { parseLxScriptInfo } from '../../src/lib/player/lx-protocol.ts'
import { adaptNeteaseMusicInfo } from '../../src/lib/player/lx-music-info.ts'
import { AudioEngine } from '../../src/lib/player/engine.ts'
import type { LxSourceRecord } from '../../src/lib/player/lx-sources.ts'
import type { Song } from '../../src/lib/types/music.ts'

const sourceUrl = 'https://raw.githubusercontent.com/wangxanshen/lx-music-source/main/gdstudio-source.js'
const song: Song = {
  id: 548823721, sourceId: 548823721, providerId: 'netease', name: 'Sneaky Snitch',
  artists: [{ id: 37952, name: 'Kevin MacLeod' }], durationMs: 0, coverUrl: '', ar: [], al: {}, dt: 0, picUrl: '',
}
const output = document.querySelector<HTMLPreElement>('#result')!
const resolveButton = document.querySelector<HTMLButtonElement>('#resolve')!
const playButton = document.querySelector<HTMLButtonElement>('#play')!
const engine = new AudioEngine()
let playableUrl = ''

resolveButton.onclick = async () => {
  resolveButton.disabled = true; output.textContent = '正在下载并初始化公开音源…'
  try {
    const script = await downloadLxScript(sourceUrl, AbortSignal.timeout(15000))
    const source: LxSourceRecord = { id: 'test', url: sourceUrl, script, info: parseLxScriptInfo(script), declarations: {}, enabled: true, allowedHosts: ['music-api.gdstudio.xyz'] }
    source.declarations = await initializeWebLxSource(source)
    output.textContent = '音源已初始化，正在解析测试曲目…'
    const result = await runWebLxSource(source, { source: 'wy', action: 'musicUrl', info: { type: '128k', musicInfo: adaptNeteaseMusicInfo(song).musicInfo } }, AbortSignal.timeout(20000))
    playableUrl = validateLxNetworkUrl(result).toString()
    output.textContent = '音源返回了 HTTPS 地址；点击播放以验证音频。'
    playButton.disabled = false
  } catch (error) { output.textContent = `解析失败：${error instanceof Error ? error.message : String(error)}` }
  finally { resolveButton.disabled = false }
}

playButton.onclick = () => {
  if (!playableUrl) return
  engine.load(playableUrl)
  void engine.play().then(() => { output.textContent = '播放已开始；请确认听到的内容为所选测试曲目。' })
    .catch(async error => {
      const mediaError = engine.audio.error?.code ?? 0
      let details = ''
      try {
        const response = await fetch(playableUrl, { headers: { Range: 'bytes=0-1' }, credentials: 'omit', referrerPolicy: 'no-referrer', signal: AbortSignal.timeout(8000) })
        const reader = response.body?.getReader()
        const first = await reader?.read()
        const bytes = first?.value
        const looksLikeMp3 = !!bytes && bytes.length >= 2 && ((bytes[0] === 0x49 && bytes[1] === 0x44) || (bytes[0] === 0xff && (bytes[1]! & 0xe0) === 0xe0))
        await reader?.cancel()
        details = `；HTTP ${response.status}，类型 ${response.headers.get('content-type') || '未知'}，MP3 标记 ${looksLikeMp3 ? '是' : '否'}，浏览器 MP3 支持 ${engine.audio.canPlayType('audio/mpeg') || '无'}`
      } catch { details = '；无法通过跨域请求读取资源状态' }
      output.textContent = `播放失败：${error instanceof Error ? error.message : String(error)}；媒体错误 ${mediaError}${details}`
    })
}
