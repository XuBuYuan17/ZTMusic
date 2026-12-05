/**
 * 发现页预览模块自检：数据/动作由页面提供，播放、跳转和横向浏览相互独立。
 * 跑法：node src/lib/components/explore-preview-modules.test.js
 */
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = file => readFile(new URL(file, import.meta.url), 'utf8')
const explore = await read('../pages/pc/Explore.svelte')
const songs = await read('./NewSongsModule.svelte')
const albums = await read('./NewAlbumsModule.svelte')
const playlists = await read('./RecommendedPlaylistsModule.svelte')
const toplists = await read('./ToplistsModule.svelte')
const card = await read('./PreviewCard.svelte')
const songRow = await read('./SongRow.svelte')
const moreButton = await read('./SongMoreButton.svelte')
const pager = await read('./DiscoveryPager.svelte')
const personal = await read('./DiscoveryPlaylists.svelte')

// ── 1) 三个模块都接受数据与动作，不自己请求 ──
for (const [name, source] of [['songs', songs], ['albums', albums], ['playlists', playlists]]) {
  assert.ok(!source.includes('ncm.'), `${name} module must not call the api`)
  assert.ok(!source.includes('loadExploreData'), `${name} module must not load page data`)
  assert.ok(!source.includes('loadToplistsData'), `${name} module must not load page data`)
  assert.ok(source.includes('$props()'), `${name} module takes props`)
}

assert.match(toplists, /expanded \? \w+ : \w+\.slice\(0, limit\)/, 'charts keep their expansion')
assert.doesNotMatch(toplists + albums, /\{#if mobile/, 'charts and albums use shared markup')
assert.ok(songs.includes('<DiscoveryPager items={songs}') && playlists.includes('<DiscoveryPager items={playlists}') && albums.includes('<DiscoveryPager items={albums} {pageSize}'), 'songs, playlists and albums pass complete lists to the swipe pager')
assert.match(albums, /--album-columns/, 'albums size their own grid from the measured width')
assert.doesNotMatch(songs + playlists + albums, /展开全部|aria-expanded/, 'horizontal sections do not need expansion')
assert.match(playlists, /collection-list/, 'featured playlists use the shared square cover grid')
assert.ok(playlists.includes('bind:clientWidth={collectionWidth}'), 'radar paging follows the actual content width')
assert.match(playlists, /columns === 2 \? 4 : columns/, 'narrow columns stack two square rows, wide columns fill one row')
assert.match(pager, /items\.slice\(index \* pageSize, \(index \+ 1\) \* pageSize\)/, 'each group owns a contiguous part of the full list')
assert.match(pager, /scroll-snap-type: x mandatory/, 'the scroll container settles on a horizontal group')
assert.doesNotMatch(pager, /discover-page-controls|chevron|翻页/, 'horizontal sections have no visible pagination controls')
assert.match(pager, /event\.pointerType !== 'mouse'/, 'touch continues to use native scrolling')
assert.match(pager, /onclickcapture=\{preventDragClick\}/, 'mouse drags suppress accidental card clicks')
assert.ok(personal.includes('onclick={() => open(playlist.key)}') && !personal.includes('discovery-hub__chevron'), 'all personal cards keep their selection action without an overlay button')

// ── 2) 播放与详情跳转保持原样 ──
assert.ok(songs.includes('onclick={() => onPlaySong?.(song)}'), 'the shared song row plays the track it shows')
assert.ok(songs.includes('bindSongRow?.(song)?.oncontextmenu(event)'), 'the more button still opens the same row menu')
assert.ok(songs.includes('<SongMoreButton') && songRow.includes('<SongMoreButton'), 'discover and playlist rows reuse the same menu control')
assert.match(moreButton, /\.song-more-icon\s*\{[^}]*rotate: 90deg/, 'the shared ellipsis is vertical')
assert.match(moreButton, /onclick=\{\(event\) => \{ event\.stopPropagation\(\); onOpen\(event\)/, 'opening the more menu cannot start playback by bubbling')
assert.ok(songs.includes('<ArtistNames artists={artistsOf(song)}'), 'songs still render clickable artists')
assert.ok(albums.includes('onSelect={() => onOpenAlbum?.(album.id)}'), 'albums keep opening by id')
assert.ok(playlists.includes('onSelect={() => onOpenPlaylist?.(playlist)}'), 'playlists keep carrying the preview object')
assert.equal((explore.match(/onOpenPlaylist\?\.\(playlist\.id as SongId, true, playlist\)/g) ?? []).length, 2, 'both playlist blocks still push with the preview object')

// ── 3) 两端共用同一批数据（模块只拿页面已加载的数据） ──
for (const state of ['songs={songs}', 'albums={exploreNewAlbums}', 'playlists={primaryPlaylists}', 'playlists={secondaryPlaylists}']) {
  assert.ok(explore.includes(state), `page passes ${state}`)
}
assert.equal((explore.match(/<NewSongsModule/g) ?? []).length, 1, 'one shared songs module')
assert.equal((explore.match(/<NewAlbumsModule/g) ?? []).length, 1, 'one shared albums module')
assert.equal((explore.match(/<RecommendedPlaylistsModule/g) ?? []).length, 2, 'one playlist module for primary and one for secondary')
assert.ok(explore.indexOf('playlists={secondaryPlaylists}') < explore.indexOf('<NewAlbumsModule'), 'radar playlists appear before albums and charts')

assert.match(albums, /grid-template-columns: repeat\(var\(--album-columns\), minmax\(0, 1fr\)\)/, 'album groups size their columns from the measured width')

// ── 5) 封面回退不塌陷 ──
assert.ok(card.includes('visibility = \'hidden\''), 'broken covers keep their box')
assert.ok(card.includes('music-cover-placeholder') && card.includes('mobile-cover-fallback'), 'missing cover has a fallback in both layouts')

console.log('explore preview modules: data/actions, playback and horizontal paging passed')
