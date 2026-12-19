const MAX_COLOR_CACHE_ENTRIES = 80
const cache = new Map<string, string>()
// 合并同 URL 的并发取色（partial/完整详情会先后请求同一封面）；失败即移除，保留重试机会
const pending = new Map<string, Promise<string | null>>()

export type Rgb = [number, number, number]

/** 从采样像素里选出现有存在感的中调主色：避开大片白/黑底和死板平均值。 */
export function dominantColor(data: ArrayLike<number>): Rgb | null {
  if (!data || data.length < 4) return null
  const bins = new Map<number, { r: number; g: number; b: number; n: number }>()
  let total = 0
  for (let i = 0; i + 3 < data.length; i += 4) {
    if (data[i + 3]! < 128) continue
    const r = data[i]!, g = data[i + 1]!, b = data[i + 2]!
    const key = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5)
    const bin = bins.get(key)
    if (bin) { bin.r += r; bin.g += g; bin.b += b; bin.n += 1 }
    else bins.set(key, { r, g, b, n: 1 })
    total += 1
  }
  if (!total) return null
  let best: Rgb | null = null
  let bestScore = -1
  for (const bin of bins.values()) {
    const r = bin.r / bin.n, g = bin.g / bin.n, b = bin.b / bin.n
    const max = Math.max(r, g, b), min = Math.min(r, g, b)
    const sat = max === 0 ? 0 : (max - min) / max
    const lum = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
    const mid = Math.max(0.2, 1 - Math.abs(lum - 0.55) / 0.55)
    const extreme = lum < 0.08 || lum > 0.94 ? 0.25 : 1
    const score = bin.n * (0.3 + sat * 2.4) * mid * extreme
    if (score > bestScore) {
      bestScore = score
      best = [Math.round(r), Math.round(g), Math.round(b)]
    }
  }
  return best
}

function rememberColor(imgUrl: string, color: string): void {
  cache.delete(imgUrl)
  cache.set(imgUrl, color)
  if (cache.size > MAX_COLOR_CACHE_ENTRIES) {
    cache.delete(cache.keys().next().value as string)
  }
}

export function extractColor(imgUrl: string): Promise<string | null> {
  const cached = cache.get(imgUrl)
  if (cached !== undefined) return Promise.resolve(cached)
  const inFlight = pending.get(imgUrl)
  if (inFlight) return inFlight

  const promise = new Promise<string | null>((resolve) => {
    const img = new Image()
    img.crossOrigin = 'anonymous'
    img.src = imgUrl

    img.onload = () => {
      try {
        const canvas = document.createElement('canvas')
        canvas.width = 50
        canvas.height = 50
        const ctx = canvas.getContext('2d', { willReadFrequently: true })
        if (!ctx) {
          resolve(null)
          return
        }
        ctx.drawImage(img, 0, 0, 50, 50)
        const color = dominantColor(ctx.getImageData(0, 0, 50, 50).data)
        if (!color) {
          resolve(null)
          return
        }
        const value = `rgb(${color.join(',')})`
        rememberColor(imgUrl, value)
        resolve(value)
      } catch {
        resolve(null)
      }
    }
    img.onerror = () => resolve(null)
  }).then((color) => {
    pending.delete(imgUrl)
    return color
  })

  pending.set(imgUrl, promise)
  return promise
}
