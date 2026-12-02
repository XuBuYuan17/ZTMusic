export function guestPlayerUrl(input: string): string {
  const text = input.trim()
  let candidate = text
  if (/^https?:\/\//i.test(text)) {
    let url: URL
    try { url = new URL(text) } catch { throw new Error('请输入有效的 B 站视频地址或 BV 号') }
    if (url.protocol !== 'https:' || !['www.bilibili.com', 'bilibili.com', 'm.bilibili.com'].includes(url.hostname) || url.port || url.username || url.password) throw new Error('请输入 B 站视频地址')
    candidate = url.pathname.split('/').find(part => /^BV[0-9A-Za-z]{10}$/.test(part)) || ''
  }
  if (!/^BV[0-9A-Za-z]{10}$/.test(candidate)) throw new Error('请输入有效的 B 站视频地址或 BV 号')
  return `https://player.bilibili.com/player.html?bvid=${candidate}&autoplay=0`
}
