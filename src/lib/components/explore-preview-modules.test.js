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
const morePrimitive = await read('./ui/MoreButton.svelte')
const pager = await read('./DiscoveryPager.svelte')
const rail = await read('./DiscoveryRail.svelte')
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
assert.ok(songs.includes('<DiscoveryPager {items} {pageSize}'), 'songs pass their page list to the swipe pager')
assert.ok(songs.includes('const items = $derived(mobile ? songs.slice(0, 6) : songs)'), 'mobile keeps the list vertical: one page of six songs, no horizontal paging')
assert.ok(albums.includes('<DiscoveryRail items={row}') && albums.includes('--album-columns'), 'albums get the same two-row treatment as the playlist block')
assert.ok(playlists.includes('<DiscoveryRail items={row}'), 'each playlist row owns its own rail so the two rows slide independently')
assert.match(albums, /Math\.floor\(\(gridWidth \+ 12\) \/ 108\)/, 'albums size their own grid from the measured width')
assert.doesNotMatch(songs + playlists + albums, /展开全部|aria-expanded/, 'horizontal sections do not need expansion')
assert.match(playlists, /collection-list/, 'featured playlists use the shared square cover grid')
assert.ok(playlists.includes('bind:clientWidth={collectionWidth}'), 'radar paging follows the actual content width')
assert.match(playlists, /twoRows \? Math\.ceil\(shown\.length \/ 2\)/, 'narrow columns stack two square rows')
assert.match(playlists, /max-width: 132px/, 'square covers stay small enough for two rows to match the song list height')
assert.match(rail, /items\.slice\(index \* pageSize, \(index \+ 1\) \* pageSize\)/, 'each group owns a contiguous part of the full list')
assert.match(rail, /scroll-snap-type: x mandatory/, 'the scroll container settles on a horizontal group')
assert.doesNotMatch(rail + pager, /discover-page-controls|chevron/, 'horizontal sections have no visible pagination controls')
assert.match(rail, /event\.pointerType !== 'mouse'/, 'touch continues to use native scrolling')
assert.match(rail, /onclickcapture=\{preventDragClick\}/, 'mouse drags suppress accidental card clicks')
assert.ok(personal.includes('onclick={() => open(playlist.key)}') && !personal.includes('discovery-hub__chevron'), 'all personal cards keep their selection action without an overlay button')
assert.ok(explore.includes('<FeaturedContent items={spotlight} loading={exploreLoading} {active}'), 'inactive mobile routes pause featured rotation')
assert.ok(featured.includes('aria-label="选择精选内容"') && featured.includes('暂停轮播'), 'featured items have keyboard controls and an autoplay toggle')
assert.ok(featured.includes('!pageVisible') && featured.includes('!canAutoplay'), 'autoplay stops while hidden and respects pointer/motion preferences')
assert.doesNotMatch(featured, /aria-live="polite"/, 'automatic featured rotation does not repeatedly interrupt screen readers')
assert.ok(explore.includes('router.prefetchPlaylists(playlists.map(playlist => playlist.id))'), 'playlist prefetch uses the bounded default burst')
assert.doesNotMatch(explore, /limit=\{8\}/, 'song preview does not pass its unused limit prop')

// ── 2) 播放与详情跳转保持原样 ──
assert.ok(songs.includes('onPlay={(row) => onPlaySong?.(row.source as SongItem)}'), 'the shared song row plays the track it shows')
assert.ok(songs.includes('bindSongRow(track as SongItem)'), 'the more button still opens the same row menu')
assert.ok(songRow.includes('<SongMoreButton'), 'playlist rows keep the shared menu control')
assert.doesNotMatch(songRow, /role="button"/, 'song rows do not turn a container with nested controls into a button')
assert.ok(songRow.includes('class="song-row-play"') && songRow.includes('tabindex="-1"'), 'track playback and programmatic menu focus remain separately accessible')
assert.ok(songs.includes('<SongList variant="rows"'), 'the discover queue reuses the same row style as the library recent list')
assert.ok(libraryRecent.includes('variant="rows"'), 'the library recent list is the shared row style too')
assert.ok(moreButton.includes('<MoreButton'), 'song rows delegate to the shared control')
assert.match(morePrimitive, /\.zt-more-glyph\s*\{[^}]*rotate: 90deg/, 'the shared ellipsis is vertical')
assert.match(morePrimitive, /onclick=\{\(event\) => \{ event\.stopPropagation\(\); onOpen\(event\)/, 'opening the more menu cannot start playback by bubbling')
assert.ok(songs.includes('toSongRows(page)'), 'discover rows go through the shared song-row normalizer')
assert.ok(songRow.includes('col-artist') && songRow.includes('artist-links'), 'songs still render clickable artists')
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
assert.ok(card.includes('music-cover-placeholder'), 'missing cover has a placeholder that keeps the square')

console.log('explore preview modules: data/actions, playback and horizontal paging passed')
