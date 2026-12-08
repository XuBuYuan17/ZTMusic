import { getSetting, setSetting } from '../utils/settings.ts'
import { formatWallpaperSize, loadWallpaperAsset, removeWallpaperAsset, saveWallpaperAsset } from '../services/wallpaper-storage.ts'

/** 资料库账号卡右上角的背景：网易云默认图 / 自定义图片 / 自定义 HTML */
export type CardBackdropMode = 'netease' | 'spectrum' | 'ambient' | 'image' | 'html'

const MODE_KEY = 'account_backdrop_mode'
const HTML_KEY = 'account_backdrop_html'
// 复用壁纸的 IndexedDB 存档，只是换一个槽位
const ASSET_KEY = 'account-card'
const HTML_LIMIT = 200_000

function parseMode(value: string): CardBackdropMode {
  return value === 'image' || value === 'html' || value === 'spectrum' || value === 'ambient' ? value : 'netease'
}

function message(error: unknown, fallback: string): string {
  const text = error && typeof error === 'object' && 'message' in error ? (error as { message?: unknown }).message : ''
  return typeof text === 'string' && text ? text : fallback
}

class CardBackdropState {
  mode = $state<CardBackdropMode>(parseMode(getSetting(MODE_KEY, 'netease')))
  html = $state(getSetting(HTML_KEY, ''))
  /** 自定义图片的 object URL；空表示没有选过图 */
  url = $state('')
  name = $state('')
  size = $state(0)
  error = $state('')
  loading = $state(false)
  initialized = $state(false)

  get hasImage() { return Boolean(this.url) }
  /** 图片/HTML 都还空着时当作没设置，卡片继续用网易云背景 */
  get custom() { return (this.mode === 'image' && this.hasImage) || (this.mode === 'html' && Boolean(this.html)) }
  get imageUrl() { return this.mode === 'image' ? this.url : '' }
  get htmlSource() { return this.mode === 'html' ? this.html : '' }
  get text() {
    if (this.mode === 'spectrum') return '模拟频谱 · 播放时动态显示'
    if (this.mode === 'ambient') return '流动色彩 · 跟随歌曲封面'
    if (this.mode === 'image') return this.hasImage ? `图片 · ${this.name} · ${formatWallpaperSize(this.size)}` : '未选择图片'
    if (this.mode === 'html') return this.html ? `HTML · ${this.html.length} 字符` : '未填写 HTML'
    return '使用网易云背景图'
  }

  async init(): Promise<void> {
    if (this.initialized) return
    this.initialized = true
    try {
      const asset = await loadWallpaperAsset(ASSET_KEY)
      if (asset?.blob) {
        this.url = URL.createObjectURL(asset.blob)
        this.name = asset.name || '自定义图片'
        this.size = Number(asset.size) || asset.blob.size || 0
      }
    } catch (error) {
      this.error = message(error, '背景图读取失败')
    }
  }

  setMode(next: CardBackdropMode): void {
    this.mode = next
    this.error = ''
    setSetting(MODE_KEY, next)
  }

  async selectFile(file: File): Promise<void> {
    if (!file.type.startsWith('image/')) { this.error = '请选择图片文件'; return }
    this.loading = true
    this.error = ''
    try {
      const asset = await saveWallpaperAsset(file, ASSET_KEY)
      if (this.url) URL.revokeObjectURL(this.url)
      this.url = URL.createObjectURL(asset.blob)
      this.name = asset.name || '自定义图片'
      this.size = Number(asset.size) || file.size
      this.setMode('image')
    } catch (error) {
      this.error = message(error, '背景图保存失败')
    } finally {
      this.loading = false
    }
  }

  async clearImage(): Promise<void> {
    this.loading = true
    this.error = ''
    try {
      await removeWallpaperAsset(ASSET_KEY)
      if (this.url) URL.revokeObjectURL(this.url)
      this.url = ''
      this.name = ''
      this.size = 0
      if (this.mode === 'image') this.setMode('netease')
    } catch (error) {
      this.error = message(error, '背景图移除失败')
    } finally {
      this.loading = false
    }
  }

  /** 存 HTML 源码；留空则退回网易云背景 */
  saveHtml(source: string): void {
    const trimmed = source.trim()
    if (trimmed.length > HTML_LIMIT) { this.error = 'HTML 不能超过 200 KB'; return }
    this.error = ''
    this.html = trimmed
    setSetting(HTML_KEY, trimmed)
    if (!trimmed) this.setMode('netease')
    else if (this.mode !== 'html') this.setMode('html')
  }

  /** 编辑中的源码与「已保存」提示都由这里托管，设置页只管把 textarea 绑到 draft */
  draft = $state(getSetting(HTML_KEY, ''))
  saved = $state(false)

  saveDraft(): void {
    this.saveHtml(this.draft)
    this.draft = this.html
    if (this.error) return
    this.saved = true
    setTimeout(() => { this.saved = false }, 2000)
  }
}

export const cardBackdrop = new CardBackdropState()
