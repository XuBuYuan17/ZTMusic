/**
 * 发现页预览模块自检：数据/动作由页面提供，播放、跳转和横向浏览相互独立。
 * 跑法：node src/lib/components/explore-preview-modules.test.js
 */
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = file => readFile(new URL(file, import.meta.url), 'utf8')
const explore = await read('../pages/pc/Explore.svelte')
const songs = await read('./NewSongsModule.svelte')
const discoverRow = await read('./DiscoverSongRow.svelte')
const albums = await read('./NewAlbumsModule.svelte')
const playlists = await read('./RecommendedPlaylistsModule.svelte')
const toplists = await read('./ToplistsModule.svelte')
const card = await read('./PreviewCard.svelte')
const songRow = await read('./SongRow.svelte')
const moreButton = await read('./SongMoreButton.svelte')
const morePrimitive = await read('./ui/MoreButton.svelte')
const personal = await read('./DiscoveryPlaylists.svelte')
const libraryRecent = await read('../pages/pc/Library.svelte')
const featured = [
  await read('./FeaturedContent.svelte'),
  await read('./FeaturedDesktop.svelte'),
  await read('./FeaturedMobile.svelte'),
].join('\n')

// ── 1) 三个模块都接受数据与动作，不自己请求 ──
for (const [name, source] of [['songs', songs], ['albums', albums], ['playlists', playlists]]) {
  assert.ok(!source.includes('ncm.'), `${name} module must not call the api`)
  assert.ok(!source.includes('loadExploreData'), `${name} module must not load page data`)
  assert.ok(!source.includes('loadToplistsData'), `${name} module must not load page data`)
  assert.ok(source.includes('$props()'), `${name} module takes props`)
}

assert.match(toplists, /expanded \? \w+ : \w+\.slice\(0, limit\)/, 'charts keep their expansion')
assert.doesNotMatch(toplists + albums, /\{#if mobile/, 'charts and albums use shared markup')
assert.match(songs, /class="guess-grid"/, 'songs use the clean three-column stream')
assert.match(songs, /class="guess-actions"/, 'play-all and refresh live in the section header')
assert.ok(songs.includes('class="guess-action__label"') && songs.includes('.guess-action:not(.guess-action--primary) { width: 30px;'), 'mobile refresh collapses to an icon while desktop keeps its label')
assert.ok(!songs.includes('radio-hero') && !songs.includes('radio-layout'), 'the dark radio hero card is removed')
assert.match(songs, /grid-template-columns: repeat\(3, minmax\(0, 1fr\)\)/, 'desktop songs are a 3-column grid')
assert.ok(songs.includes('<DiscoverSongRow'), 'the song stream renders the compact discover row')
assert.ok(songs.includes('const BATCH_SIZE = 6') && songs.includes('visibleRows'), 'the song module keeps six songs per batch')
assert.match(albums, /<PreviewCard/, 'albums use the shared clean square card')
assert.ok(albums.includes('PAGE_SIZE = 6') && albums.includes('class="album-pager"'), 'new releases page six cards at a time')
assert.ok(!albums.includes('DiscoveryRail') && !albums.includes('music-discovery-body'), 'new releases are a clean full-width row')
assert.match(playlists, /class="clean-grid-6"/, 'playlist tabs render the clean six-column grid')
assert.ok(playlists.includes('role="tablist"') && playlists.includes('pl-tab'), 'playlist and radar lists merge into lightweight tabs')
assert.ok(playlists.includes('<PreviewCard'), 'playlists use the shared clean square card')
assert.ok(!playlists.includes('ed-pl') && !playlists.includes('aspect-ratio: 5 / 6') && !playlists.includes('PlaylistHand'), 'playlist covers are clean 1:1 squares without the editorial overlay')
assert.match(toplists, /class="charts-row"/, 'toplists are compressed into a row')
assert.ok(toplists.includes('chart-pill') && toplists.includes('chart-icon'), 'toplist items render as light gradient pills')
assert.ok(!toplists.includes('toplist-index'), 'the tall toplist table is removed')
assert.ok(!explore.slice(explore.indexOf('<NewSongsModule'), explore.indexOf('<RecommendedPlaylistsModule')).includes('discovery-ledger'), 'the discover modules sit full width without a shared ledger')
assert.ok(personal.includes('onclick={() => open(playlist.key)}') && !personal.includes('discovery-hub__chevron'), 'all personal cards keep their selection action without an overlay button')
assert.ok(explore.includes('<FeaturedContent items={spotlight} loading={exploreLoading} {active}'), 'inactive mobile routes pause featured rotation')
assert.ok(featured.includes('aria-label="选择精选内容"') && featured.includes('暂停轮播'), 'featured items have keyboard controls and an autoplay toggle')
assert.ok(featured.includes('!pageVisible') && featured.includes('!canAutoplay'), 'autoplay stops while hidden and respects pointer/motion preferences')
assert.doesNotMatch(featured, /aria-live="polite"/, 'automatic featured rotation does not repeatedly interrupt screen readers')
assert.ok(explore.includes('router.prefetchPlaylists(playlists.map(playlist => playlist.id))'), 'playlist prefetch uses the bounded default burst')
assert.doesNotMatch(explore, /limit=\{8\}/, 'song preview does not pass its unused limit prop')

// ── 2) 播放与详情跳转保持原样 ──
assert.ok(songs.includes('onPlaySong?.(row.source as SongItem)'), 'the song stream plays the track it shows')
assert.ok(songs.includes('bindSongRow(track as SongItem)'), 'the more button still opens the same row menu')
assert.ok(discoverRow.includes('useTrackLike') && discoverRow.includes('useTrackLike(() => row.id'), 'the like button reuses the shared track-like state')
assert.ok(discoverRow.includes('<SongMoreButton'), 'compact discover rows keep the shared menu control')
assert.ok(discoverRow.includes('onOpenArtist') && discoverRow.includes('artist.id'), 'songs still render clickable artists')
assert.ok(libraryRecent.includes('variant="rows"'), 'the library recent list keeps the shared row style')
assert.ok(moreButton.includes('<MoreButton'), 'song rows delegate to the shared control')
assert.match(morePrimitive, /\.zt-more-glyph\s*\{[^}]*transform: rotate\(90deg\)/, 'the shared ellipsis is vertical')
assert.match(morePrimitive, /onclick=\{\(event\) => \{ event\.stopPropagation\(\); onOpen\(event\)/, 'opening the more menu cannot start playback by bubbling')
assert.ok(songs.includes('toSongRows(songs)'), 'discover rows go through the shared song-row normalizer')
assert.ok(songRow.includes('col-artist') && songRow.includes('artist-links'), 'shared song rows keep clickable artists')
assert.ok(albums.includes('onSelect={() => onOpenAlbum?.(album.id)}'), 'albums keep opening by id')
assert.ok(playlists.includes('onSelect={() => onOpenPlaylist?.(playlist)}'), 'playlists keep opening with the preview object')
assert.equal((explore.match(/onOpenPlaylist\?\.\(playlist\.id as SongId, true, playlist\)/g) ?? []).length, 1, 'playlist tabs still push with the preview object')

// ── 3) 两端共用同一批数据（模块只拿页面已加载的数据） ──
for (const state of ['songs={songs}', 'albums={exploreNewAlbums}', 'tabs={playlistTabs}']) {
  assert.ok(explore.includes(state), `page passes ${state}`)
}
assert.ok(explore.includes('primaryPlaylists') && explore.includes('secondaryPlaylists'), 'page derives both tabs from the same loaded lists')
assert.equal((explore.match(/<NewSongsModule/g) ?? []).length, 1, 'one shared songs module')
assert.equal((explore.match(/<NewAlbumsModule/g) ?? []).length, 1, 'one shared albums module')
assert.equal((explore.match(/<RecommendedPlaylistsModule/g) ?? []).length, 1, 'one merged playlist tab module')
assert.ok(explore.indexOf('tabs={playlistTabs}') < explore.indexOf('<NewAlbumsModule'), 'playlist tabs appear before albums and charts')
assert.ok(explore.indexOf('<NewAlbumsModule') < explore.indexOf('<ToplistsModule'), 'charts stay at the bottom')

assert.match(albums, /class="clean-grid-6"/, 'albums share the clean six-column grid')

// ── 5) 封面回退不塌陷 ──
assert.ok(card.includes('visibility = \'hidden\''), 'broken covers keep their box')
assert.ok(card.includes('clean-cover-placeholder'), 'missing cover has a placeholder that keeps the square')

console.log('explore preview modules: data/actions, playback and clean layout passed')