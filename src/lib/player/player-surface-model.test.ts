import assert from 'node:assert/strict'
import { buildSurfaceMenu, canEditOnlinePlaylist, surfaceTrackInfo } from './player-surface-model.ts'
import type { CompactTrack } from './queue.ts'

const track: CompactTrack = { id: 17, name: 'Track', ar: [{ id: 1, name: 'Artist' }], al: { id: 2, name: 'Album', picUrl: '' }, dt: 180000, picUrl: '' }
assert.equal(surfaceTrackInfo(track).firstArtist?.id, 1)
assert.equal(surfaceTrackInfo(track).album?.id, 2)
assert.deepEqual(surfaceTrackInfo(null).artists, [])
assert.equal(canEditOnlinePlaylist(track, 17), true)
assert.equal(canEditOnlinePlaylist({ ...track, source: 'bilibili' }, 'BV1234567890'), false)
assert.equal(canEditOnlinePlaylist({ ...track, source: 'local' }, 17), false)
assert.equal(canEditOnlinePlaylist({ ...track, source: 'webdav' }, 17), false)
assert.equal(canEditOnlinePlaylist(null, 17), false)

const noop = () => {}
const options = {
  layout: 'desktop' as const, nested: false, hasTrack: true, liked: false, likeBusy: false,
  shareBusy: false, canEditPlaylist: false, hasAlbum: true, hasArtist: true,
  hasTranslation: true, showTranslation: true,
  actions: { like: noop, queue: noop, share: noop, add: noop, remove: noop, album: noop, artist: noop, quality: noop, translation: noop, comments: noop, songs: noop, playlists: noop, appearance: noop },
}
const desktop = buildSurfaceMenu(options)
const mobile = buildSurfaceMenu({ ...options, layout: 'mobile', nested: true })
assert.deepEqual(desktop.map(item => item.label).sort(), mobile.filter(item => item.label !== '切换应用外观').map(item => item.label).sort())
for (const menu of [desktop, mobile]) {
  assert.equal(menu.find(item => item.label === '添加到歌单')?.disabled, true)
  assert.equal(menu.find(item => item.label === '显示译文')?.checked, true)
  assert.equal(menu.find(item => item.label === '音源与词源')?.keepOpen, true)
  assert.equal(menu.some(item => item.label === '播放器主题'), false)
}
assert.equal(buildSurfaceMenu({ ...options, hasTranslation: false }).some(item => item.label === '显示译文'), false)
assert.equal(buildSurfaceMenu({ ...options, shareBusy: true }).find(item => item.label === '分享')?.disabled, true)
const biliMenu = buildSurfaceMenu({ ...options, biliFavorite: true })
assert.equal(biliMenu.find(item => item.label === '管理 B 站收藏')?.disabled, false)
assert.equal(biliMenu.find(item => item.label === '管理 B 站收藏')?.icon, 'star-outline')
assert.equal(buildSurfaceMenu({ ...options, biliFavorite: true, liked: true }).find(item => item.label === '管理 B 站收藏')?.icon, 'star')
assert.ok(!biliMenu.some(item => ['添加到歌单', '从歌单移除', '专辑', '歌手', '热评', '相似歌单'].includes(item.label)))
assert.ok(!desktop.some(item => item.label.includes('不喜欢')))
assert.equal(buildSurfaceMenu({ ...options, actions: { ...options.actions, dislike: noop } }).find(item => item.icon === 'heart-off')?.label, '不喜欢（仅本机推荐）')
assert.equal(buildSurfaceMenu({ ...options, disliked: true, actions: { ...options.actions, dislike: noop } }).find(item => item.icon === 'heart-off')?.label, '撤销不喜欢')
console.log('player surface model: track metadata, source-safe playlists and shared menu policies passed')
