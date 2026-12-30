// 移植自 plugins/tauri-plugin-zt-player/android/src/main/java/PlaybackService.kt：包名与 COMMAND 常量改为 com.zheting.zt_player 命名空间。
package com.zheting.zt_player

import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import org.json.JSONArray
import org.json.JSONObject

@androidx.annotation.OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    companion object {
        const val COMMAND = "com.zheting.zt_player.EXECUTE"
        // Main-thread lifecycle flag only; do not keep a destroyed service alive.
        @Volatile var active: Boolean = false
            private set
    }
    private lateinit var playbackStore: NativePlaybackStore
    private lateinit var player: ExoPlayer
    private lateinit var resolver: StreamResolver
    private lateinit var journal: ListeningJournal
    private lateinit var bluetoothLyrics: BluetoothLyricsPublisher
    private lateinit var lyrics: NativeLyricsRepository
    private var session: MediaSession? = null
    private var overlay: LyricsOverlayConnection? = null
    private val overlayPrefs by lazy { getSharedPreferences("overlay-lyrics", MODE_PRIVATE) }
    private val bluetoothLyricsPrefs by lazy { getSharedPreferences("bluetooth-lyrics", MODE_PRIVATE) }
    private val loudnessPrefs by lazy { getSharedPreferences("playback-loudness", MODE_PRIVATE) }
    private var userVolume = 1f
    private var attenuationDb: Double? = null
    private var expectedVolume = 1f
    private var revision = 0L
    private var queueTimeline: Timeline? = null
    private var queueRevision = 0L
    private var snapshotTracks = JSONArray()
    private var lastJournalTrackId = ""
    private data class SourceSwitch(val id: String, val index: Int, val previous: StreamResolver.ManualSource?, val quality: String, val token: String, val choice: String, val remember: Boolean, val position: Long)
    private var sourceSwitch: SourceSwitch? = null
    private var sourceNotice = ""
    private var sourceSwitchToken = ""
    private var sourceSwitchStatus = "idle"
    private val liveActivity = LiveActivityRouter()
    private val handler = Handler(Looper.getMainLooper())
    private var lastCheckpointSignature = ""
    private val checkpoint = object : Runnable {
        override fun run() {
            checkpointListening()
            // 整条队列序列化写盘很贵：换歌、进度跨过 10 秒档、播放状态变化时才落盘
            val step = if (player.isPlaying) 10_000L else 60_000L
            val signature = "${player.currentMediaItem?.mediaId.orEmpty()}|${player.currentMediaItemIndex}|${player.currentPosition / step}|${player.isPlaying}|${player.playbackParameters.speed}"
            if (signature != lastCheckpointSignature) {
                lastCheckpointSignature = signature
                persistPlayback()
            }
            // 暂停后放慢节奏：后台空闲时不必每 5 秒唤醒一次
            handler.postDelayed(this, if (player.isPlaying) 5000L else 30_000L)
        }
    }

    override fun onCreate() {
        super.onCreate()
        PlaybackDiagnostics.mark(this, "PlaybackService.onCreate")
        playbackStore = NativePlaybackStore(this)
        revision = playbackStore.silentSnapshot().optLong("revision", 0)
        resolver = StreamResolver(this) { id, attenuation, version ->
            handler.post {
                if (active && resolver.isCurrent(version) && player.currentMediaItem?.mediaId == id) {
                    attenuationDb = attenuation
                    applyOutputVolume()
                }
            }
        }
        val source = ResolvingDataSource.Factory(DefaultDataSource.Factory(this,
            DefaultHttpDataSource.Factory().setUserAgent(StreamResolver.BROWSER_UA).setAllowCrossProtocolRedirects(false)), resolver)
        PlaybackDiagnostics.mark(this, "ExoPlayer.build.begin")
        player = ExoPlayer.Builder(this).setMediaSourceFactory(DefaultMediaSourceFactory(source)).build().apply {
            PlaybackDiagnostics.mark(this@PlaybackService, "ExoPlayer.build.end")
            PlaybackDiagnostics.mark(this@PlaybackService, "setAudioAttributes.begin handleFocus=true playWhenReady=$playWhenReady state=$playbackState")
            setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true)
            PlaybackDiagnostics.mark(this@PlaybackService, "setAudioAttributes.end")
            setHandleAudioBecomingNoisy(true)
        }
        journal = ListeningJournal(this)
        lyrics = NativeLyricsRepository(this, resolver)
        bluetoothLyrics = BluetoothLyricsPublisher(player, lyrics).apply {
            setEnabled(bluetoothLyricsPrefs.getBoolean("enabled", false))
        }
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_READY) {
                    val pending = sourceSwitch ?: return
                    if (pending.id != player.currentMediaItem?.mediaId || pending.index != player.currentMediaItemIndex) { cancelSourceSwitch(); return }
                    if (pending.remember) resolver.rememberBinding(pending.id, pending.choice)
                    sourceSwitch = null
                    sourceSwitchStatus = "success"
                    sourceNotice = ""
                }
            }
            override fun onEvents(player: Player, events: Player.Events) {
                persistPlayback()
                checkpointListening()
                bluetoothLyrics.sync()
                liveActivity.update(LivePlayerState(player.currentMediaItem?.mediaId.orEmpty(), canonicalTitle(), canonicalArtist(), player.isPlaying, player.currentPosition))
                overlay?.trackChanged()
            }
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                PlaybackDiagnostics.mark(this@PlaybackService, "playWhenReady=$playWhenReady reason=$reason state=${player.playbackState}")
            }
            override fun onPlaybackSuppressionReasonChanged(playbackSuppressionReason: Int) {
                PlaybackDiagnostics.mark(this@PlaybackService, "playbackSuppressionReason=$playbackSuppressionReason")
            }
            override fun onVolumeChanged(volume: Float) {
                PlaybackDiagnostics.mark(this@PlaybackService, "playerVolume.changed")
                if (kotlin.math.abs(volume - expectedVolume) > 0.0001f) {
                    userVolume = volume.coerceIn(0f, 1f)
                    applyOutputVolume()
                }
            }
            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                val id = mediaItem?.mediaId.orEmpty()
                if (id != lastJournalTrackId || sourceSwitch?.let { it.id != id || it.index != player.currentMediaItemIndex } == true) {
                    if (id != lastJournalTrackId) resolver.allowBinding(lastJournalTrackId)
                    if (resolver.manualSource?.id != id) resolver.clearManualSource()
                    cancelSourceSwitch()
                    sourceNotice = ""
                }
                if (id == lastJournalTrackId) return
                attenuationDb = resolver.cachedAttenuation(id)
                applyOutputVolume()
                lastJournalTrackId = id
                try { journal.transition(player) }
                catch (_: android.database.SQLException) { Log.w("ZTMusic", "[Listening] native storage unavailable") }
            }
            override fun onPlayerError(error: PlaybackException) {
                Log.w("ZTMusic", "[Media3] playback error code=${error.errorCode}")
                attenuationDb = null
                applyOutputVolume()
                val id = player.currentMediaItem?.mediaId.orEmpty()
                val rollback = sourceSwitch
                if (rollback != null && rollback.id == id && rollback.index == player.currentMediaItemIndex) {
                    rollbackSourceSwitch(rollback)
                    return
                }
                if (resolver.effectiveSource(id) != null) {
                    resolver.ignoreBinding(id)
                    resolver.clearManualSource()
                    sourceNotice = "所选音源失效，已恢复自动解析"
                    player.prepare()
                    return
                }
                if (resolver.rejectCurrent(id)) player.prepare()
            }
        })
        val builder = MediaSession.Builder(this, player).setCallback(object : MediaSession.Callback {
            override fun onConnect(session: MediaSession, controller: MediaSession.ControllerInfo): MediaSession.ConnectionResult {
                val default = super.onConnect(session, controller)
                if (!default.isAccepted) return default
                return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
                    .setAvailablePlayerCommands(default.availablePlayerCommands.buildUpon().apply {
                        if (controller.uid != Process.myUid()) {
                            remove(Player.COMMAND_SET_MEDIA_ITEM)
                            remove(Player.COMMAND_CHANGE_MEDIA_ITEMS)
                        }
                    }.build())
                    .setAvailableSessionCommands(default.availableSessionCommands.buildUpon().apply {
                        if (controller.uid == Process.myUid()) add(SessionCommand(COMMAND, Bundle.EMPTY))
                    }.build()).build()
            }
            override fun onCustomCommand(session: MediaSession, controller: MediaSession.ControllerInfo, command: SessionCommand, args: Bundle): ListenableFuture<SessionResult> {
                if (controller.uid != Process.myUid() || command.customAction != COMMAND) return Futures.immediateFuture(SessionResult(SessionResult.RESULT_ERROR_PERMISSION_DENIED))
                return try {
                    val payload = JSONObject(args.getString("payload") ?: "{}")
                    val result = execute(payload)
                    Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS, Bundle().apply { putString("snapshot", result.toString()) }))
                } catch (_: Exception) {
                    Log.w("ZTMusic", "[Media3] invalid command rejected")
                    Futures.immediateFuture(SessionResult(SessionResult.RESULT_ERROR_BAD_VALUE))
                }
            }
        })
        packageManager.getLaunchIntentForPackage(packageName)?.let { intent ->
            builder.setSessionActivity(PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        }
        // Load authoritative native queue metadata without prepare(), play() or audio focus.
        restorePausedQueue()
        PlaybackDiagnostics.mark(this, "MediaSession.build.begin")
        session = builder.build()
        PlaybackDiagnostics.mark(this, "MediaSession.build.end")
        active = true
        handler.post(checkpoint)
        Log.i("ZTMusic", "[Media3] standard service created api=${android.os.Build.VERSION.SDK_INT}")
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    private fun execute(payload: JSONObject): JSONObject {
        val data = payload.optJSONObject("data") ?: JSONObject()
        PlaybackDiagnostics.mark(this, "service.command=" + payload.optString("action"))
        when (payload.getString("action")) {
            "state" -> return snapshot()
            "lyricsSync" -> {
                val accepted = lyrics.accept(player, data)
                if (accepted) { bluetoothLyrics.sync(); overlay?.trackChanged() }
                return JSONObject().put("accepted", accepted)
            }
            "lyricsInvalidate" -> {
                lyrics.invalidate(player, data.getString("key"))
                bluetoothLyrics.sync(); overlay?.trackChanged()
                return JSONObject().put("accepted", true)
            }
            "queue", "start" -> {
                val start = payload.getString("action") == "start"
                val wantsPlay = data.optBoolean("playWhenReady", true)
                if (start) {
                    cancelSourceSwitch()
                    sourceNotice = ""
                    resolver.clearManualSource()
                    resolver.allowBindings()
                    if (!wantsPlay) player.pause()
                }
                resolver.configure(data)
                playbackStore.configure(data)
                val tracks = data.getJSONArray("tracks")
                require(tracks.length() <= 5000)
                require(tracks.toString().toByteArray(Charsets.UTF_8).size <= 192 * 1024)
                val items = (0 until tracks.length()).map { index -> mediaItem(tracks.getJSONObject(index)) }
                val selected = data.optInt("index", 0)
                require(items.isEmpty() || selected in items.indices)
                val same = items.size == player.mediaItemCount && items.indices.all { player.getMediaItemAt(it).mediaId == items[it].mediaId }
                if (payload.getString("action") == "queue" && same) {
                    // Queue edits must not reset a currently playing source or its position.
                } else if (payload.getString("action") == "queue"
                    && items.size > player.mediaItemCount
                    && selected == player.currentMediaItemIndex
                    && (0 until player.mediaItemCount).all { player.getMediaItemAt(it).mediaId == items[it].mediaId }) {
                    // Recommendation refills append without re-preparing the current source.
                    player.addMediaItems(items.drop(player.mediaItemCount))
                } else {
                    val requested = data.optDouble("position", 0.0)
                    require(requested.isFinite() && requested >= 0)
                    val position = if (payload.getString("action") == "queue") {
                        if (items.getOrNull(selected)?.mediaId == player.currentMediaItem?.mediaId) player.currentPosition else 0L
                    } else requested.toLong()
                    player.setMediaItems(items, selected.coerceAtLeast(0), position)
                    player.prepare()
                }
                applyMode(data.optString("mode", "list"))
                ensureOverlay()
                bluetoothLyrics.sync()
                if (start && wantsPlay) player.play()
            }
            "switchSource" -> switchSource(data)
            "play" -> { if (player.playbackState == Player.STATE_IDLE) player.prepare(); player.play() }
            "pause" -> player.pause()
            "next" -> player.seekToNextMediaItem()
            "previous" -> player.seekToPreviousMediaItem()
            "seek" -> { val position = data.getDouble("position"); require(position.isFinite() && position >= 0); player.seekTo(position.toLong()) }
            "volume" -> { val value = data.getDouble("volume"); require(value.isFinite()); userVolume = value.toFloat().coerceIn(0f, 1f); applyOutputVolume() }
            "loudness" -> { require(data.has("enabled") && data.get("enabled") is Boolean); loudnessPrefs.edit().putBoolean("enabled", data.getBoolean("enabled")).apply(); applyOutputVolume() }
            "mode" -> applyMode(data.getString("mode"))
            "stop" -> {
                bluetoothLyrics.playbackStopped()
                cancelSourceSwitch(); sourceNotice = ""; resolver.clearManualSource()
                player.stop(); player.clearMediaItems(); overlay?.close(); overlay = null; liveActivity.stop()
                lastJournalTrackId = ""
            }
            "journal" -> { journal.sample(player); return journal.read(data.optLong("cursor", 0)) }
            "bluetoothLyrics" -> {
                val enabled = data.optBoolean("enabled", false)
                bluetoothLyricsPrefs.edit().putBoolean("enabled", enabled).apply()
                bluetoothLyrics.setEnabled(enabled)
            }
            "overlay" -> {
                if (data.optBoolean("enabled")) {
                    require(android.provider.Settings.canDrawOverlays(this))
                    overlayPrefs.edit().putBoolean("enabled", true).apply()
                    if (overlay == null) overlay = LyricsOverlayConnection(this, player, lyrics)
                    overlay?.configure(data)
                } else {
                    overlayPrefs.edit().putBoolean("enabled", false).apply()
                    overlay?.close(); overlay = null
                }
            }
            else -> throw IllegalArgumentException("Unknown playback action")
        }
        return snapshot().also { playbackStore.save(it) }
    }

    /** Resolve off the main thread in the UI; this command only commits a validated URL. */
    private fun switchSource(data: JSONObject) {
        val item = player.currentMediaItem ?: throw IllegalStateException("No track")
        val id = data.getString("id")
        val index = data.getInt("index")
        require(id == item.mediaId && index == player.currentMediaItemIndex)
        require(item.localConfiguration?.uri?.host in setOf("song", "bili") && (id.matches(Regex("[1-9][0-9]{0,18}")) || id.matches(Regex("BV[0-9A-Za-z]{10}"))))
        val token = data.getString("token")
        require(token.matches(Regex("[a-zA-Z0-9-]{1,80}")) && sourceSwitch == null)
        val choice = data.getString("choice")
        val level = data.getString("quality")
        require(level in setOf("standard", "higher", "exhigh", "lossless"))
        val cross = resolver.crossSource(id, choice)
        val remember = data.optBoolean("remember", false)
        require(!remember || choice == "auto" || cross != null)
        val source = if (choice == "auto") null else cross ?: run {
            require(id.matches(Regex("[1-9][0-9]{0,18}")) && (choice == "netease" || choice.matches(Regex("plugin:[a-z0-9][a-z0-9-]{2,63}"))))
            val raw = data.getString("url")
            require(raw.length in 1..8192)
            val uri = java.net.URI(raw)
            require(uri.scheme == "https" && !uri.host.isNullOrEmpty() && uri.userInfo == null && uri.fragment == null)
            val attenuation = data.optDouble("attenuationDb", Double.NaN).takeIf { it.isFinite() && it in -60.0..0.0 }
            StreamResolver.ManualSource(id, choice, Uri.parse(raw), attenuation)
        }
        val position = player.currentPosition.coerceAtLeast(0)
        val playWhenReady = player.playWhenReady
        val pending = SourceSwitch(id, index, resolver.effectiveSource(id), resolver.quality, token, choice, remember, position)
        sourceSwitch = pending
        sourceSwitchToken = token
        sourceSwitchStatus = "pending"
        sourceNotice = ""
        resolver.ignoreBinding(id)
        resolver.selectSource(source, level)
        // Do not replace the MediaItem: its canonical ID, queue, artwork and journal stay intact.
        player.stop()
        player.seekTo(index, position)
        player.prepare()
        player.playWhenReady = playWhenReady
        handler.postDelayed({
            if (sourceSwitch?.token == token) {
                if (player.currentMediaItem?.mediaId == id && player.currentMediaItemIndex == index) rollbackSourceSwitch(pending)
                else cancelSourceSwitch()
                persistPlayback()
            }
        }, 15000L)
    }

    private fun cancelSourceSwitch() {
        if (sourceSwitch != null) sourceSwitchStatus = "cancelled"
        sourceSwitch = null
    }

    private fun rollbackSourceSwitch(pending: SourceSwitch) {
        sourceSwitch = null
        sourceSwitchStatus = "failed"
        resolver.ignoreBinding(pending.id)
        resolver.selectSource(pending.previous, pending.quality)
        sourceNotice = "切换失败，正在恢复上一个音源"
        val resume = player.playWhenReady
        player.stop()
        player.seekTo(pending.index, pending.position)
        player.prepare()
        player.playWhenReady = resume
    }

    private fun applyMode(mode: String) {
        require(mode in setOf("list", "shuffle", "repeat"))
        player.shuffleModeEnabled = mode == "shuffle"
        player.repeatMode = if (mode == "repeat") Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_ALL
    }

    private fun applyOutputVolume() {
        val factor = if (loudnessPrefs.getBoolean("enabled", false)) Loudness.factor(attenuationDb) else 1f
        expectedVolume = (userVolume * factor).coerceIn(0f, 1f)
        if (kotlin.math.abs(player.volume - expectedVolume) > 0.0001f) player.volume = expectedVolume
    }

    private fun syncOverlayPermission() {
        val requested = overlayPrefs.getBoolean("enabled", false)
        val permitted = android.provider.Settings.canDrawOverlays(this)
        if (!permitted) {
            overlay?.close()
            overlay = null
            return
        }
        if (requested && overlay == null) overlay = LyricsOverlayConnection(this, player, lyrics)
        if (!requested && overlay != null) {
            overlay?.close()
            overlay = null
        }
    }

    private fun ensureOverlay() {
        syncOverlayPermission()
    }

    private fun mediaItem(track: JSONObject): MediaItem {
        val id = track.get("id").toString()
        require(id.isNotBlank() && id.length <= 256)
        val source = track.optString("nativeUri", "ztmusic://song/$id")
        val uri = Uri.parse(source)
        require(uri.scheme == "ztmusic" && uri.host in setOf("song", "bili", "local"))
        val artists = track.optJSONArray("ar") ?: JSONArray()
        val names = (0 until artists.length()).map { artists.optJSONObject(it)?.optString("name").orEmpty() }.joinToString(" / ")
        val album = track.optJSONObject("al") ?: JSONObject()
        val metadata = MediaMetadata.Builder().setTitle(track.optString("name")).setArtist(names).setAlbumTitle(album.optString("name"))
            .setExtras(Bundle().apply { putString("track", track.toString()) })
        val cover = track.optString("picUrl").ifEmpty { album.optString("picUrl") }
        if (cover.startsWith("https://")) metadata.setArtworkUri(Uri.parse(cover))
        return MediaItem.Builder().setMediaId(id).setUri(uri).setMediaMetadata(metadata.build()).build()
    }

    private fun canonicalTitle(): String {
        val item = player.currentMediaItem ?: return ""
        return try {
            JSONObject(item.mediaMetadata.extras?.getString("track") ?: "{}").optString("name").ifBlank {
                item.mediaMetadata.title?.toString().orEmpty()
            }
        } catch (_: Exception) { item.mediaMetadata.title?.toString().orEmpty() }
    }

    private fun canonicalArtist(): String {
        val item = player.currentMediaItem ?: return ""
        return try {
            val raw = JSONObject(item.mediaMetadata.extras?.getString("track") ?: "{}")
            val artists = raw.optJSONArray("ar") ?: JSONArray()
            (0 until artists.length()).map { artists.optJSONObject(it)?.optString("name").orEmpty() }
                .filter { it.isNotBlank() }.joinToString(" / ").ifBlank { item.mediaMetadata.artist?.toString().orEmpty() }
        } catch (_: Exception) { item.mediaMetadata.artist?.toString().orEmpty() }
    }

    private fun snapshot(): JSONObject {
        val timeline = player.currentTimeline
        if (timeline !== queueTimeline) {
            queueTimeline = timeline
            queueRevision = revision + 1
            snapshotTracks = JSONArray().apply { for (i in 0 until player.mediaItemCount) put(JSONObject(player.getMediaItemAt(i).mediaMetadata.extras?.getString("track") ?: "{}")) }
        }
        syncOverlayPermission()
        val overlayPermission = android.provider.Settings.canDrawOverlays(this)
        val overlayRequested = overlayPrefs.getBoolean("enabled", false)
        return JSONObject().apply {
            put("revision", ++revision)
            put("overlayPermission", overlayPermission)
            put("overlayRequested", overlayRequested)
            put("overlayEnabled", overlayPermission && overlayRequested && overlay != null)
            put("overlayVisible", overlay?.visible == true)
            put("bluetoothLyricsEnabled", bluetoothLyrics.isEnabled)
            put("overlaySettings", JSONObject().apply {
                put("locked", overlayPrefs.getBoolean("locked", false))
                put("through", overlayPrefs.getBoolean("through", false))
                put("bilingual", overlayPrefs.getBoolean("bilingual", true))
                put("opacity", overlayPrefs.getFloat("opacity", 0.9f).toDouble())
                put("fontSize", overlayPrefs.getFloat("fontSize", 18f).toDouble())
                put("font", overlayPrefs.getString("font", "sans-serif") ?: "sans-serif")
            })
            put("anchorPosition", player.currentPosition.coerceAtLeast(0))
            put("anchorTimestamp", System.currentTimeMillis())
            put("playbackSpeed", player.playbackParameters.speed)
            put("duration", player.duration.takeIf { it != C.TIME_UNSET } ?: 0)
            put("playing", player.isPlaying)
            put("playWhenReady", player.playWhenReady)
            put("loading", player.playbackState == Player.STATE_BUFFERING)
            put("ended", player.playbackState == Player.STATE_ENDED)
            put("index", if (player.mediaItemCount == 0) -1 else player.currentMediaItemIndex)
            put("volume", userVolume)
            put("mode", if (player.shuffleModeEnabled) "shuffle" else if (player.repeatMode == Player.REPEAT_MODE_ONE) "repeat" else "list")
            put("error", player.playerError?.errorCodeName ?: "")
            put("audioSourceChoice", resolver.effectiveSource(player.currentMediaItem?.mediaId.orEmpty())?.choice ?: "auto")
            put("audioSourceNotice", sourceNotice)
            put("sourceSwitchToken", sourceSwitchToken)
            put("sourceSwitchStatus", sourceSwitchStatus)
            put("queueRevision", queueRevision)
            put("tracks", snapshotTracks)
        }
    }

    private fun checkpointListening() {
        try { journal.sample(player) }
        catch (_: android.database.SQLException) { Log.w("ZTMusic", "[Listening] checkpoint failed; retrying later") }
    }

    private fun persistPlayback() { playbackStore.save(snapshot()) }

    private fun restorePausedQueue() {
        val saved = playbackStore.silentSnapshot()
        userVolume = saved.optDouble("volume", 1.0).toFloat().coerceIn(0f, 1f)
        applyOutputVolume()
        val tracks = saved.getJSONArray("tracks")
        if (tracks.length() == 0) return
        try {
            resolver.configure(playbackStore.configuration())
            val items = (0 until tracks.length()).map { mediaItem(tracks.getJSONObject(it)) }
            player.setMediaItems(items, saved.getInt("index"), saved.getLong("anchorPosition"))
            applyMode(saved.getString("mode"))
            userVolume = saved.getDouble("volume").toFloat().coerceIn(0f, 1f)
            applyOutputVolume()
            PlaybackDiagnostics.mark(this, "native.queue.restored paused=true prepared=false")
        } catch (_: Exception) {
            player.clearMediaItems()
            Log.w("ZTMusic", "[Media3] invalid native checkpoint discarded")
        }
    }

    override fun onDestroy() {
        active = false
        persistPlayback()
        handler.removeCallbacksAndMessages(null)
        checkpointListening(); journal.close()
        bluetoothLyrics.close()
        overlay?.close(); liveActivity.stop()
        lyrics.close()
        session?.release(); session = null
        player.release()
        super.onDestroy()
    }
}
