<script lang="ts">
  import { formatDuration } from '../../format.ts'
  import type { LocalTrack } from '../../stores/local-music.svelte.ts'
  import { audioFormatLabel, isLosslessFormat, sourceLabel } from '../../local-music/track-list.ts'
  import Icon from '../ui/Icon.svelte'

  let { track, index, mobile = false, active = false, playing = false, onPlay, onMenu, onDelete }: {
    track: LocalTrack
    index: number
    mobile?: boolean
    active?: boolean
    playing?: boolean
    onPlay: () => void
    onMenu?: () => void
    onDelete: () => void
  } = $props()

  const artist = $derived(track.ar?.map((item) => item.name).join(' / ') || (track.source === 'webdav' ? 'WebDAV' : '未知歌手'))
  const album = $derived(track.al?.name || '本地音乐')
  const format = $derived(audioFormatLabel(track))
  const source = $derived(sourceLabel(track))
</script>

<div class="local-track" class:active role="listitem">
  <button class="local-track-main" type="button" onclick={onPlay} aria-label={'播放 ' + track.name}>
    {#if !mobile}
      <span class="local-track-index">{playing ? '▶' : index + 1}</span>
    {/if}
    <span class="local-track-cover"><Icon name="music-note" size={20} /></span>
    <span class="local-track-copy">
      <strong>{track.name}</strong>
      {#if mobile}
        <small>
          <span>{artist}</span>
          {#if format}<em class="local-format" class:lossless={isLosslessFormat(format)}>{format}</em>{/if}
        </small>
      {/if}
    </span>
    {#if !mobile}
      <span class="local-track-meta"><span>{artist}</span><small>{album}</small></span>
      <span class="local-track-badges">
        {#if format}<em class="local-format" class:lossless={isLosslessFormat(format)}>{format}</em>{/if}
        <span class="local-source-tag">{source}</span>
      </span>
      <span class="local-track-duration">{track.dt ? formatDuration(track.dt) : '--:--'}</span>
    {/if}
  </button>
  {#if mobile}
    <button class="local-track-menu" type="button" aria-label={'更多操作：' + track.name} aria-haspopup="dialog" onclick={onMenu}>
      <Icon name="more" size={20} />
    </button>
  {:else}
    <button class="local-track-delete" type="button" onclick={onDelete} aria-label={'从曲库移除 ' + track.name} title={track.source === 'webdav' ? '移除本次 WebDAV 结果' : '从曲库移除'}>
      <Icon name="trash" size={17} />
    </button>
  {/if}
</div>
