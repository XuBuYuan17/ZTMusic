/** Each candidate must be a local proxy URL, never a raw signed CDN address. */
export function validatedBiliUrls(result: { url?: unknown; urls?: unknown }, origin: string): string[] {
  const raw = Array.isArray(result.urls) && result.urls.length ? result.urls : [result.url]
  const urls: string[] = []
  for (const value of raw.slice(0,3)) {
    if (typeof value !== 'string' || !value) continue
    try {
      const url = new URL(value,origin)
      const viaPreview = url.origin === origin && url.pathname.startsWith('/__bili_preview/stream/')
      const viaDesktop = url.pathname.startsWith('/audio/') && !url.username && !url.password &&
        ((url.protocol === 'biliaudio:' && url.hostname === 'localhost' && !url.port) ||
         (url.protocol === 'http:' && url.hostname === 'biliaudio.localhost' && !url.port))
      if ((viaPreview || viaDesktop) && !urls.includes(url.href)) urls.push(url.href)
    } catch { /* invalid candidate */ }
  }
  if (!urls.length) throw new Error('B 站播放地址无效')
  return urls
}
