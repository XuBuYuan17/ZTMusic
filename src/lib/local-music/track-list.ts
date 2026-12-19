import type { LocalTrack } from '../stores/local-music.svelte.ts'

export type LocalSourceFilter = 'all' | 'local' | 'webdav'
export type LocalSort = 'recent' | 'name' | 'artist'

const AUDIO_EXTENSIONS = new Set(['aac', 'flac', 'm4a', 'mp3', 'oga', 'ogg', 'opus', 'wav'])
const LOSSY_MIME_LABELS: Array<[string, string]> = [['flac', 'FLAC'], ['wav', 'WAV'], ['mpeg', 'MP3'], ['mp4', 'M4A'], ['aac', 'AAC'], ['ogg', 'OGG'], ['opus', 'OPUS']]

function extensionOf(value: unknown): string {
  const cleaned = String(value || '').split(/[?#]/)[0] || ''
  return cleaned.toLowerCase().match(/\.([a-z0-9]+)$/)?.[1] || ''
}

export function audioFormatLabel(track: Pick<LocalTrack, 'fileName' | 'remoteUrl' | 'name' | 'mime'>): string {
  for (const value of [track.fileName, track.remoteUrl, track.name]) {
    const ext = extensionOf(value)
    if (AUDIO_EXTENSIONS.has(ext)) return ext === 'oga' ? 'OGG' : ext.toUpperCase()
  }
  const mime = String(track.mime || '').toLowerCase()
  return LOSSY_MIME_LABELS.find(([key]) => mime.includes(key))?.[1] || ''
}

export function isLosslessFormat(label: string): boolean {
  return label === 'FLAC' || label === 'WAV'
}

export function sourceLabel(track: Pick<LocalTrack, 'source'>): string {
  return track.source === 'webdav' ? '云端' : '本机'
}

export function selectLocalTracks(tracks: readonly LocalTrack[], source: LocalSourceFilter, query: string, sort: LocalSort): LocalTrack[] {
  const keyword = query.trim().toLowerCase()
  const picked = tracks.filter((track) => {
    if (source === 'local' && track.source === 'webdav') return false
    if (source === 'webdav' && track.source !== 'webdav') return false
    if (!keyword) return true
    return [
      track.name,
      track.ar?.map((artist) => artist.name).join(' '),
      track.al?.name,
      track.fileName,
      track.remoteUrl,
    ].some((value) => String(value || '').toLowerCase().includes(keyword))
  })
  if (sort === 'recent') return picked
  const collator = new Intl.Collator('zh-Hans-CN', { numeric: true, sensitivity: 'base' })
  const artistOf = (track: LocalTrack) => track.ar?.map((item) => item.name).join(' / ') || ''
  return picked
    .map((track, index) => ({ track, index }))
    .sort((a, b) => {
      const left = sort === 'name' ? a.track.name : artistOf(a.track)
      const right = sort === 'name' ? b.track.name : artistOf(b.track)
      return collator.compare(String(left || ''), String(right || '')) || a.index - b.index
    })
    .map((item) => item.track)
}

export function webDavHost(url: string): string {
  try {
    return new URL(url).host || url
  } catch {
    return url
  }
}

async function readDirectoryEntries(reader: FileSystemDirectoryReader): Promise<FileSystemEntry[]> {
  const entries: FileSystemEntry[] = []
  for (;;) {
    const batch = await new Promise<FileSystemEntry[]>((resolve) => reader.readEntries(resolve, () => resolve([])))
    if (!batch.length) return entries
    entries.push(...batch)
  }
}

async function walkEntry(entry: FileSystemEntry, files: File[]): Promise<void> {
  if (entry.isFile) {
    const file = await new Promise<File | null>((resolve) => {
      (entry as FileSystemFileEntry).file(resolve, () => resolve(null))
    })
    if (file) files.push(file)
    return
  }
  if (!entry.isDirectory) return
  const entries = await readDirectoryEntries((entry as FileSystemDirectoryEntry).createReader())
  for (const child of entries) await walkEntry(child, files)
}

/** 桌面端整窗拖入：展开文件夹后返回所有文件（浏览器走 HTML5 DnD，Tauri 关闭原生 dragDrop 后同样生效） */
export async function collectDroppedFiles(dataTransfer: DataTransfer): Promise<File[]> {
  const entries = Array.from(dataTransfer.items || [])
    .filter((item) => item.kind === 'file')
    .map((item) => item.webkitGetAsEntry?.() || null)
  if (!entries.some(Boolean)) return Array.from(dataTransfer.files || [])
  const files: File[] = []
  for (const entry of entries) {
    if (entry) await walkEntry(entry, files)
  }
  return files
}
