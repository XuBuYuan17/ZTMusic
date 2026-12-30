// 移植自 plugins/tauri-plugin-zt-player/android/src/main/java/BluetoothLyricsPublisher.kt，只改了包名。
package com.zheting.zt_player

import android.os.Handler
import android.os.Looper
import androidx.media3.common.Player
import org.json.JSONArray
import org.json.JSONObject

/**
 * Mirrors the currently sung lyric line into the active MediaSession metadata.
 *
 * Android's Bluetooth AVRCP, lock-screen and many OEM lyric modules consume the
 * session title rather than an app-specific lyric field. While lyric publishing
 * is enabled we therefore expose the lyric as the single primary text tier and
 * temporarily clear artist/album secondary tiers. This avoids OEM island UIs
 * rendering the same media item as mismatched large/small text. Canonical track
 * metadata is restored when the feature is disabled, playback stops, or tracks
 * change.
 */
internal class BluetoothLyricsPublisher(
    private val player: Player,
    private val lyrics: NativeLyricsRepository,
) {
    private data class Identity(val title: String, val artist: String, val album: String)

    companion object {
        private const val TICK_MS = 180L
    }

    private val handler = Handler(Looper.getMainLooper())
    private var enabled = false
    private var closed = false
    private var ticking = false
    private var trackId = ""
    private var identity = Identity("", "", "")
    private var trackKey = ""
    private var trackIndex = -1
    private var lastPublishedTitle: String? = null

    private val tick = object : Runnable {
        override fun run() {
            ticking = false
            if (closed || !enabled) return
            syncTrack()
            publishCurrentLine()
            if (player.isPlaying) scheduleTick()
        }
    }

    val isEnabled: Boolean get() = enabled

    fun setEnabled(value: Boolean) {
        if (closed || enabled == value) return
        enabled = value
        if (value) {
            syncTrack(force = true)
            sync()
        } else {
            restoreTrack(trackId, identity)
            resetTrack()
            stopTicking()
        }
    }

    /** Cheap to call from Player.Listener; network work starts only per track. */
    fun sync() {
        if (closed || !enabled) return
        // Post rather than mutating a MediaItem inside its own listener callback.
        if (ticking && !player.isPlaying) stopTicking()
        if (!ticking) { ticking = true; handler.post(tick) }
    }

    fun playbackStopped() {
        if (closed) return
        restoreTrack(trackId, identity)
        resetTrack()
        stopTicking()
    }

    private fun syncTrack(force: Boolean = false) {
        val item = player.currentMediaItem
        val nextId = item?.mediaId.orEmpty()
        val nextKey = NativeLyricsRepository.key(item)
        val nextIndex = player.currentMediaItemIndex
        if (!force && nextKey == trackKey && nextIndex == trackIndex) return
        if (trackId.isNotEmpty()) restoreTrack(trackId, identity)
        trackId = nextId
        trackKey = nextKey
        trackIndex = nextIndex
        lastPublishedTitle = null
        identity = identityOf(
            item?.mediaMetadata?.extras?.getString("track"),
            item?.mediaMetadata?.title?.toString().orEmpty(),
            item?.mediaMetadata?.artist?.toString().orEmpty(),
            item?.mediaMetadata?.albumTitle?.toString().orEmpty(),
        )
    }

    private fun publishCurrentLine() {
        if (!enabled || trackId.isEmpty()) return
        if (!player.isPlaying) {
            if (lastPublishedTitle != null) restoreTrack(trackId, identity)
            lastPublishedTitle = null
            return
        }
        val lines = lyrics.lines(player)
        val position = player.currentPosition.coerceAtLeast(0)
        val index = NativeLyricTimeline.indexAt(lines, position)
        val line = lines.getOrNull(index)?.text?.trim().orEmpty()
        if (line.isEmpty()) {
            if (lastPublishedTitle != null) restoreTrack(trackId, identity)
            lastPublishedTitle = null
            return
        }
        val itemIndex = player.currentMediaItemIndex
        if (itemIndex < 0 || itemIndex >= player.mediaItemCount || NativeLyricsRepository.key(player.currentMediaItem) != trackKey) return
        if (line == lastPublishedTitle && player.currentMediaItem?.mediaMetadata?.title?.toString() == line) return

        val item = player.getMediaItemAt(itemIndex)
        val metadata = item.mediaMetadata.buildUpon()
            .setTitle(line)
            .setDisplayTitle(line)
            .setArtist(null)
            .setAlbumTitle(null)
            .build()
        lastPublishedTitle = line
        player.replaceMediaItem(itemIndex, item.buildUpon().setMediaMetadata(metadata).build())
    }

    private fun restoreTrack(id: String, canonical: Identity) {
        if (id.isEmpty() || canonical.title.isEmpty()) return
        val index = trackIndex.takeIf { it in 0 until player.mediaItemCount && NativeLyricsRepository.key(player.getMediaItemAt(it)) == trackKey }
            ?: (0 until player.mediaItemCount).firstOrNull { NativeLyricsRepository.key(player.getMediaItemAt(it)) == trackKey && player.getMediaItemAt(it).mediaMetadata.displayTitle?.toString() == lastPublishedTitle } ?: -1
        if (index < 0) return
        val item = player.getMediaItemAt(index)
        val metadata = item.mediaMetadata
        if (
            metadata.title?.toString().orEmpty() == canonical.title &&
            metadata.displayTitle == null &&
            metadata.artist?.toString().orEmpty() == canonical.artist &&
            metadata.albumTitle?.toString().orEmpty() == canonical.album
        ) return
        val restored = metadata.buildUpon()
            .setTitle(canonical.title)
            .setDisplayTitle(null)
            .setArtist(canonical.artist)
            .setAlbumTitle(canonical.album)
            .build()
        player.replaceMediaItem(index, item.buildUpon().setMediaMetadata(restored).build())
    }

    private fun identityOf(
        rawTrack: String?,
        fallbackTitle: String,
        fallbackArtist: String,
        fallbackAlbum: String,
    ): Identity {
        return try {
            val track = JSONObject(rawTrack ?: "{}")
            val title = track.optString("name").ifBlank { fallbackTitle }
            val artists = track.optJSONArray("ar") ?: JSONArray()
            val artist = (0 until artists.length())
                .map { artists.optJSONObject(it)?.optString("name").orEmpty() }
                .filter { it.isNotBlank() }
                .joinToString(" / ")
                .ifBlank { fallbackArtist }
            val album = track.optJSONObject("al")?.optString("name").orEmpty().ifBlank { fallbackAlbum }
            Identity(title, artist, album)
        } catch (_: Exception) {
            Identity(fallbackTitle, fallbackArtist, fallbackAlbum)
        }
    }

    private fun scheduleTick() {
        if (closed || !enabled || ticking || !player.isPlaying) return
        ticking = true
        handler.postDelayed(tick, TICK_MS)
    }

    private fun stopTicking() {
        ticking = false
        handler.removeCallbacks(tick)
    }

    private fun resetTrack() {
        trackId = ""
        identity = Identity("", "", "")
        trackKey = ""
        trackIndex = -1
        lastPublishedTitle = null
    }

    fun close() {
        if (closed) return
        restoreTrack(trackId, identity)
        closed = true
        enabled = false
        stopTicking()
        resetTrack()
    }
}
