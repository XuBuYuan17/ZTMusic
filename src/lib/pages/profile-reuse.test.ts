/**
 * 歌手页 / 他人主页复用公共模块的自检。
 * 跑法：node --experimental-strip-types src/lib/pages/profile-reuse.test.ts
 */
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = (file: string) => readFile(new URL(file, import.meta.url), 'utf8')
const artist = await read('./ArtistPage.svelte')
const home = await read('./pc/Home.svelte')
const shells = await Promise.all([
  read('../components/layout/DesktopPageHost.svelte'),
  read('../../../apps/mobile/src/components/MobileApp.svelte'),
])

// ── 1) 按真实重复点复用 ──
assert.ok(artist.includes("import PlaylistTrackTable from '../components/PlaylistTrackTable.svelte'"), 'artist songs use the playlist track adapter')
assert.ok(artist.includes('showHeader={false}') && artist.includes('tracks={visibleSongs}'), 'artist keeps the headerless layout and its own hot-song selection')
assert.ok(artist.includes('rowActions={songActions?.bindRow ?? null}'), 'artist keeps the shared row menu')
assert.ok(!artist.includes('<table class="track-table">'), 'artist no longer renders its own table')

// ── 2) 关注、身份与页面特有内容保留 ──
assert.ok(artist.includes('onToggleFollow'), 'artist follow stays on the page')
assert.ok(artist.includes('artist.followed'), 'follow state still drives the button')
assert.ok(!artist.includes('onOpenUser') && !artist.includes('网易云账号') && !artist.includes('artist-profile-link'), 'artist no longer links to a removed user profile page')
assert.ok(!artist.includes('artist-profile-btn'), 'desktop account button is removed')
assert.ok(artist.includes('artist-albums'), 'albums section is page specific and kept')
assert.ok(artist.includes('showAllSongs'), 'the show-all toggle for songs is kept')
assert.ok(artist.includes('disabled={!songs.length}'), 'play all disables when there is nothing to play')

// ── 3) 首页个人资料仍复用共享 Hero 与社交预览 ──
assert.ok(home.includes("import UserProfileHero from '../../components/UserProfileHero.svelte'"), 'own profile reuses the shared hero')
assert.ok(home.includes('<UserProfileHero {profile} isOwn />'), 'own profile keeps the isOwn identity')
assert.ok(home.includes("import SocialPreviewSection from '../../components/SocialPreviewSection.svelte'"), 'own profile keeps social previews')
assert.ok(home.includes('followsPreview={profile.followsPreview}'), 'home passes the data it already loaded')
assert.ok(!home.includes('onOpenUser'), 'home no longer links to the removed user profile page')

// ── 4) 两端只渲染歌手页，不再注册用户主页 ──
assert.ok(shells[0].includes('loadArtistPage') && !shells[0].includes('loadUserProfilePage') && !shells[0].includes('UserProfilePage'), 'desktop host renders artist only')
assert.ok(shells[1].includes("import ArtistPage") && !shells[1].includes('UserProfilePage'), 'mobile shell renders artist only')

// ── 5) 不把不同业务数据合成一个类型 ──
assert.ok(artist.includes('interface ArtistTrack') || artist.includes('type ArtistTrack'), 'artist keeps its own track type')
assert.ok(!artist.includes('UserProfileData'), 'artist page does not pretend to be a user profile')

console.log('artist/home pages: shared modules, removed user profile route and separate types passed')
