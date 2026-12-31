package com.zheting.zt_player

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaController
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor
import org.json.JSONArray
import org.json.JSONObject

/**
 * Android 原生能力的 Flutter 入口。
 *
 * 通道约定（Dart 侧见 `lib/zt_player.dart`）：入参是 Map，返回值统一是 JSON 字符串，
 * 成功带 `ok: true`，未实现或异常走 `result.error`，由 Dart 侧降级为 null。
 * 选 JSON 字符串而不是标准 MessageCodec 的 Map，是为了跟 `zt_core` 的 FFI 约定一致，
 * 后续移植 Media3 那批大对象时不用再改通道协议。
 *
 * 播放控制面：`MediaController` 绑到 [PlaybackService]（同 UID 才会被授予自定义会话命令，
 * 见 PlaybackService 的 `onConnect`），命令优先走 `sendCustomCommand`，让服务自己解析音源、
 * 写检查点、同步悬浮歌词/蓝牙歌词；服务侧表达不了的形态（播放直链不是 `ztmusic://`）
 * 退回 controller 的标准 Player 命令直接设置队列。两条路径都会触发服务内部的 `Player.Listener`，
 * 所以听歌日志与 `NativePlaybackStore` 检查点照常落盘。
 */
@androidx.annotation.OptIn(UnstableApi::class)
class ZtPlayerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private lateinit var channel: MethodChannel
    private lateinit var stateChannel: EventChannel
    private lateinit var appContext: Context

    private val mainHandler = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { runnable -> mainHandler.post(runnable) }
    private var controllerFuture: ListenableFuture<MediaController>? = null
    private var controller: MediaController? = null
    private var connecting = false
    private var detached = false
    private var sink: EventChannel.EventSink? = null
    private var lastPublished = ""
    private val pendingActions = ArrayList<(MediaController?) -> Unit>()

    /** 队列解析出来的单曲，`sessionUri`/`directUri` 决定走哪条下发路径。 */
    private class QueueItem(
        val id: String,
        val title: String,
        val artist: String,
        val album: String,
        val coverUrl: String,
        val durationMs: Long,
        val headers: Map<String, String>,
        val sessionUri: Uri?,
        val directUri: Uri?,
        val mediaUri: Uri?,
    ) {
        /** 网易云曲目形状，`PlaybackService.mediaItem()` 与 `snapshot().tracks` 都读它。 */
        fun trackJson(): JSONObject {
            val track = JSONObject().put("id", id).put("name", title)
            if (artist.isNotBlank()) track.put("ar", JSONArray().put(JSONObject().put("name", artist)))
            if (album.isNotBlank() || coverUrl.isNotBlank()) {
                val albumJson = JSONObject()
                if (album.isNotBlank()) albumJson.put("name", album)
                if (coverUrl.isNotBlank()) albumJson.put("picUrl", coverUrl)
                track.put("al", albumJson)
            }
            if (coverUrl.isNotBlank()) track.put("picUrl", coverUrl)
            if (durationMs > 0) track.put("dt", durationMs)
            if (sessionUri != null) track.put("nativeUri", sessionUri.toString())
            if (directUri != null) track.put("directUrl", directUri.toString())
            if (headers.isNotEmpty()) {
                val headerJson = JSONObject()
                headers.forEach { (key, value) -> headerJson.put(key, value) }
                track.put("headers", headerJson)
            }
            return track
        }
    }

    /** `MethodChannel.Result` 只能回复一次；控制器回调可能超时失败后再到达，这里兜住重复回复。 */
    private class ReplyOnce(private val result: MethodChannel.Result) {
        private var done = false
        fun success(payload: JSONObject) {
            if (done) return
            done = true
            result.success(payload.put("ok", true).toString())
        }

        fun error(code: String, message: String?, details: String? = null) {
            if (done) return
            done = true
            result.error(code, message, details)
        }
    }

    private val playerListener = object : Player.Listener {
        override fun onEvents(player: Player, events: Player.Events) {
            publishState()
        }
    }

    private val sessionListener = object : MediaController.Listener {
        override fun onDisconnected(disconnected: MediaController) {
            if (controller === disconnected) controller = null
            publishState()
        }
    }

    private val ticker = object : Runnable {
        override fun run() {
            if (sink == null) return
            publishState()
            if (sink != null) mainHandler.postDelayed(this, STATE_TICK_MS)
        }
    }

    private val connectTimeout = Runnable {
        if (!connecting) return@Runnable
        Log.w(TAG, "zt_player 连接 PlaybackService 超时")
        // 放开连接闸门，让下一次命令能重新发起绑定；挂着的 future 交给 releaseFuture 取消并释放。
        connecting = false
        controllerFuture?.let { runCatching { MediaController.releaseFuture(it) } }
        controllerFuture = null
        drainPending(null)
        publishState()
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        detached = false
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
        stateChannel = EventChannel(binding.binaryMessenger, STATE_CHANNEL)
        stateChannel.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        detached = true
        channel.setMethodCallHandler(null)
        stateChannel.setStreamHandler(null)
        sink = null
        mainHandler.removeCallbacks(ticker)
        mainHandler.removeCallbacks(connectTimeout)
        drainPending(null)
        val stale = controller
        controller = null
        controllerFuture?.let { runCatching { MediaController.releaseFuture(it) } }
        controllerFuture = null
        runCatching { stale?.release() }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val reply = ReplyOnce(result)
        when (call.method) {
            "prepare" -> withController(reply) { control -> prepareQueue(call, control, reply) }
            "play" -> withController(reply) { control ->
                sendServiceCommand(control, JSONObject().put("action", "play")) { snapshot ->
                    if (snapshot == null) runCatching {
                        if (control.playbackState == Player.STATE_IDLE) control.prepare()
                        control.play()
                    }
                    replyState(reply, control, snapshot)
                }
            }
            "pause" -> withController(reply) { control ->
                sendServiceCommand(control, JSONObject().put("action", "pause")) { snapshot ->
                    if (snapshot == null) runCatching { control.pause() }
                    replyState(reply, control, snapshot)
                }
            }
            "seek" -> withController(reply) { control ->
                val position = call.argument<Number>("positionMs")?.toLong()
                if (position == null || position < 0) reply.error("invalid_arguments", "seek 需要非负的 positionMs")
                else {
                    val payload = JSONObject().put("action", "seek").put("data", JSONObject().put("position", position.toDouble()))
                    sendServiceCommand(control, payload) { snapshot ->
                        if (snapshot == null) runCatching { control.seekTo(position) }
                        replyState(reply, control, snapshot)
                    }
                }
            }
            "stop" -> withController(reply) { control -> stopPlayback(control, reply) }
            "next" -> withController(reply) { control -> skipTrack(control, reply, forward = true) }
            "previous" -> withController(reply) { control -> skipTrack(control, reply, forward = false) }
            "setVolume" -> withController(reply) { control -> setVolumeCommand(call, control, reply) }
            "setPlayMode" -> withController(reply) { control -> setPlayModeCommand(call, control, reply) }
            "switchSource" -> withController(reply) { control -> switchSourceCommand(call, control, reply) }
            "setOverlayEnabled" -> withController(reply) { control -> setOverlayEnabledCommand(call, control, reply) }
            "setBluetoothLyricsEnabled" -> withController(reply) { control ->
                toggleSettingCommand(call, control, reply, "bluetoothLyrics")
            }
            "setLoudnessEnabled" -> withController(reply) { control ->
                toggleSettingCommand(call, control, reply, "loudness")
            }
            "lyricsSync" -> withController(reply) { control -> lyricsSyncCommand(call, control, reply) }
            "lyricsInvalidate" -> withController(reply) { control -> lyricsInvalidateCommand(call, control, reply) }
            "getState" -> withController(reply) { control ->
                sendServiceCommand(control, JSONObject().put("action", "state")) { snapshot ->
                    replyState(reply, control, snapshot, withSnapshot = true)
                }
            }
            else -> syncCall(call, reply)
        }
    }

    // ---- EventChannel：播放状态流 ----

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        if (events == null) return
        sink = events
        lastPublished = ""
        mainHandler.removeCallbacks(ticker)
        if (!detached) {
            if (controller?.isConnected != true) startConnection()
            publishState()
            mainHandler.postDelayed(ticker, STATE_TICK_MS)
        }
    }

    override fun onCancel(arguments: Any?) {
        // 取消订阅只停推送：listener 挂在 controller 上，随 onDetachedFromEngine 一起释放，不留在 sink 上。
        sink = null
        lastPublished = ""
        mainHandler.removeCallbacks(ticker)
    }

    private fun publishState() {
        val active = sink ?: return
        val payload = runCatching {
            val control = controller?.takeIf { it.isConnected }
            if (control == null) idleState() else stateJson(control)
        }.getOrNull() ?: return
        val text = payload.toString()
        if (text == lastPublished) return
        lastPublished = text
        try {
            active.success(text)
        } catch (error: Exception) {
            Log.w(TAG, "zt_player 状态推送失败", error)
            sink = null
            mainHandler.removeCallbacks(ticker)
        }
    }

    // ---- MediaController 连接 ----

    /** 控制器就绪后执行 [action]；连接失败/超时用 [reply] 回错，不让 Dart 侧的 Future 悬着。 */
    private fun withController(reply: ReplyOnce, action: (MediaController) -> Unit) {
        val current = controller?.takeIf { it.isConnected }
        if (current != null) {
            runControlAction(current, reply, action)
            return
        }
        if (detached) {
            reply.error("plugin_detached", "插件已从 Flutter 引擎解绑")
            return
        }
        pendingActions.add({ control ->
            if (control == null) reply.error("controller_unavailable", "无法连接原生播放服务", null)
            else runControlAction(control, reply, action)
        })
        startConnection()
    }

    private fun runControlAction(control: MediaController, reply: ReplyOnce, action: (MediaController) -> Unit) {
        try {
            action(control)
        } catch (error: Exception) {
            Log.w(TAG, "zt_player 播放控制命令失败", error)
            reply.error("playback_command_failed", error.message ?: error.javaClass.simpleName, Log.getStackTraceString(error))
        }
    }

    private fun startConnection() {
        if (detached || connecting) return
        val pending = controllerFuture
        if (pending != null && !pending.isDone) return
        if (pending != null) {
            runCatching { MediaController.releaseFuture(pending) }
            controllerFuture = null
        }
        val stale = controller
        if (stale != null) {
            controller = null
            runCatching { stale.release() }
        }
        connecting = true
        mainHandler.postDelayed(connectTimeout, CONNECT_TIMEOUT_MS)
        val future = try {
            MediaController.Builder(appContext, SessionToken(appContext, ComponentName(appContext, PlaybackService::class.java)))
                .setListener(sessionListener)
                .buildAsync()
        } catch (error: Exception) {
            Log.w(TAG, "zt_player 建立 MediaController 失败", error)
            connecting = false
            mainHandler.removeCallbacks(connectTimeout)
            drainPending(null)
            return
        }
        controllerFuture = future
        future.addListener({
            connecting = false
            mainHandler.removeCallbacks(connectTimeout)
            if (detached) {
                runCatching { MediaController.releaseFuture(future) }
                controllerFuture = null
                return@addListener
            }
            val control = try {
                if (future.isCancelled) null else future.get()
            } catch (error: Exception) {
                null
            }
            if (control == null || !control.isConnected) {
                runCatching { MediaController.releaseFuture(future) }
                controllerFuture = null
                controller = null
                drainPending(null)
                publishState()
                return@addListener
            }
            controller = control
            runCatching { control.addListener(playerListener) }
            drainPending(control)
            publishState()
        }, mainExecutor)
    }

    private fun drainPending(control: MediaController?) {
        if (pendingActions.isEmpty()) return
        val actions = ArrayList(pendingActions)
        pendingActions.clear()
        for (action in actions) {
            try {
                action(control)
            } catch (error: Exception) {
                Log.w(TAG, "zt_player 排队命令执行失败", error)
            }
        }
    }

    // ---- 播放命令 ----

    private fun prepareQueue(call: MethodCall, control: MediaController, reply: ReplyOnce) {
        val items = parseQueue(call.argument<Any?>("queue"))
        if (items == null) {
            reply.error("invalid_arguments", "queue 需要对象数组，每项含非空 id（≤256 字符），数量不超过 $MAX_QUEUE_SIZE")
            return
        }
        if (items.isEmpty()) {
            reply.error("empty_queue", "队列为空，清理队列请用 stop")
            return
        }
        val invalid = items.firstOrNull { it.mediaUri == null }
        if (invalid != null) {
            reply.error("invalid_arguments", "曲目 ${invalid.id} 没有可用播放地址")
            return
        }
        val startIndex = call.argument<Number>("startIndex")?.toInt()?.coerceIn(0, items.size - 1) ?: 0
        val positionMs = call.argument<Number>("positionMs")?.toLong()?.takeIf { it >= 0 } ?: 0L
        val playWhenReady = call.argument<Any?>("playWhenReady") != false
        val mode = call.argument<Any?>("mode")?.toString()?.takeIf { it in MODES } ?: "list"
        val tracks = JSONArray()
        items.forEach { tracks.put(it.trackJson()) }
        // 服务的 mediaItem() 只接受 ztmusic:// 地址，且整队序列化后有 192KB 上限（与 execute 里的 require 一致）。
        val useService = items.all { it.directUri == null } && tracks.toString().toByteArray(Charsets.UTF_8).size <= MAX_TRACKS_BYTES
        if (!useService) {
            if (applyQueueDirectly(control, items, startIndex, positionMs, playWhenReady, mode)) replyState(reply, control, null)
            else reply.error("playback_command_failed", "直接设置原生队列失败")
            return
        }
        val data = JSONObject()
            .put("tracks", tracks)
            .put("index", startIndex)
            .put("position", positionMs.toDouble())
            .put("playWhenReady", playWhenReady)
            .put("mode", mode)
        // 服务每次 start 都会 resolver.configure(data)，缺字段等于把音源基址/ cookie / 音质重置成默认值，
        // 所以上一次写进 configuration 的同名字段要继承下来（显式传入的优先）。
        val previous = runCatching { NativePlaybackStore(appContext).configuration() }.getOrNull() ?: JSONObject()
        for (key in RESOLVER_KEYS) {
            val value = call.argument<Any?>(key)?.toString() ?: previous.optString(key).takeIf { it.isNotEmpty() }
            if (!value.isNullOrEmpty()) data.put(key, value)
        }
        sendServiceCommand(control, JSONObject().put("action", "start").put("data", data)) { snapshot ->
            if (snapshot != null) replyState(reply, control, snapshot)
            else if (applyQueueDirectly(control, items, startIndex, positionMs, playWhenReady, mode)) {
                // 命令被服务拒绝（配置非法、超限、会话命令未授予）：退回到直接设置队列。
                replyState(reply, control, null)
            } else {
                reply.error("playback_command_failed", "下发播放队列失败")
            }
        }
    }

    /** 直接往服务的 ExoPlayer 写队列；返回 false 表示控制器拒绝（已释放/越界），由调用方回错，避免主线程抛异常。 */
    private fun applyQueueDirectly(
        control: MediaController,
        items: List<QueueItem>,
        startIndex: Int,
        positionMs: Long,
        playWhenReady: Boolean,
        mode: String,
    ): Boolean {
        val mediaItems = items.mapNotNull { item -> item.mediaUri?.let { uri -> buildMediaItem(item, uri) } }
        if (mediaItems.isEmpty()) return false
        val applied = runCatching {
            control.setMediaItems(mediaItems, startIndex.coerceIn(0, mediaItems.size - 1), positionMs)
            control.prepare()
            control.setPlayWhenReady(playWhenReady)
        }.isSuccess
        // 直链队列不走服务的 applyMode，播放模式在 controller 上补齐（会话未授予时 media3 只会忽略）。
        runCatching {
            control.setShuffleModeEnabled(mode == "shuffle")
            control.setRepeatMode(if (mode == "repeat") Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_ALL)
        }
        return applied
    }

    private fun stopPlayback(control: MediaController, reply: ReplyOnce) {
        sendServiceCommand(control, JSONObject().put("action", "stop")) { snapshot ->
            if (snapshot == null) runCatching {
                control.stop()
                control.clearMediaItems()
            }
            replyState(reply, control, snapshot)
        }
    }

    /** 上一首/下一首：与服务的 `seekToNextMediaItem`/`seekToPreviousMediaItem` 语义一致（受模式影响，不做跨端跳转）。 */
    private fun skipTrack(control: MediaController, reply: ReplyOnce, forward: Boolean) {
        val action = if (forward) "next" else "previous"
        sendServiceCommand(control, JSONObject().put("action", action)) { snapshot ->
            if (snapshot == null) runCatching {
                if (forward) control.seekToNextMediaItem() else control.seekToPreviousMediaItem()
            }
            replyState(reply, control, snapshot)
        }
    }

    private fun setVolumeCommand(call: MethodCall, control: MediaController, reply: ReplyOnce) {
        val volume = call.argument<Number>("volume")?.toDouble()
        if (volume == null || !volume.isFinite() || volume < 0.0 || volume > 1.0) {
            reply.error("invalid_arguments", "setVolume 需要 0..1 的 volume")
            return
        }
        val payload = JSONObject().put("action", "volume").put("data", JSONObject().put("volume", volume))
        sendServiceCommand(control, payload) { snapshot ->
            // 服务侧会把用户音量乘上响度均衡系数；退回 controller 时只能直接设输出音量。
            if (snapshot == null) runCatching { control.volume = volume.toFloat() }
            replyState(reply, control, snapshot)
        }
    }

    private fun setPlayModeCommand(call: MethodCall, control: MediaController, reply: ReplyOnce) {
        val mode = call.argument<String>("mode")
        if (mode == null || mode !in MODES) {
            reply.error("invalid_arguments", "setPlayMode 需要 list/repeat/shuffle")
            return
        }
        val payload = JSONObject().put("action", "mode").put("data", JSONObject().put("mode", mode))
        sendServiceCommand(control, payload) { snapshot ->
            if (snapshot == null) runCatching {
                control.setShuffleModeEnabled(mode == "shuffle")
                control.setRepeatMode(if (mode == "repeat") Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_ALL)
            }
            replyState(reply, control, snapshot)
        }
    }

    /** 换音源完全由服务的 `StreamResolver` 完成，没有 controller 侧兜底：服务拒绝即回错。 */
    private fun switchSourceCommand(call: MethodCall, control: MediaController, reply: ReplyOnce) {
        val id = call.argument<String>("id")?.takeIf { it.isNotBlank() }
        val index = call.argument<Number>("index")?.toInt()
        val token = call.argument<String>("token")?.takeIf { TOKEN_PATTERN.matches(it) }
        val choice = call.argument<String>("choice")?.takeIf { it.isNotBlank() }
        val quality = call.argument<String>("quality") ?: "standard"
        if (id == null || index == null || index < 0 || token == null || choice == null || quality !in QUALITIES) {
            reply.error(
                "invalid_arguments",
                "switchSource 需要 id/index≥0/token(1..80 位字母数字或 -)/choice，quality 为 standard|higher|exhigh|lossless",
            )
            return
        }
        val data = JSONObject()
            .put("id", id)
            .put("index", index)
            .put("token", token)
            .put("choice", choice)
            .put("quality", quality)
        if (call.argument<Any?>("remember") == true) data.put("remember", true)
        call.argument<String>("url")?.takeIf { it.isNotBlank() }?.let { data.put("url", it) }
        call.argument<Number>("attenuationDb")?.toDouble()
            ?.takeIf { it.isFinite() && it in -60.0..0.0 }
            ?.let { data.put("attenuationDb", it) }
        val payload = JSONObject().put("action", "switchSource").put("data", data)
        sendServiceCommand(control, payload) { snapshot ->
            if (snapshot != null) replyState(reply, control, snapshot)
            else reply.error("playback_command_failed", "原生播放服务拒绝了 switchSource 命令")
        }
    }

    private fun setOverlayEnabledCommand(call: MethodCall, control: MediaController, reply: ReplyOnce) {
        val enabled = call.argument<Any?>("enabled") as? Boolean
        if (enabled == null) {
            reply.error("invalid_arguments", "setOverlayEnabled 需要布尔值 enabled")
            return
        }
        if (enabled && !android.provider.Settings.canDrawOverlays(appContext)) {
            reply.error("permission_denied", "缺少悬浮窗权限（SYSTEM_ALERT_WINDOW）")
            return
        }
        val data = JSONObject().put("enabled", enabled)
        (call.argument<Any?>("bilingual") as? Boolean)?.let { data.put("bilingual", it) }
        (call.argument<Any?>("locked") as? Boolean)?.let { data.put("locked", it) }
        (call.argument<Any?>("through") as? Boolean)?.let { data.put("through", it) }
        call.argument<Number>("opacity")?.toDouble()?.takeIf { it.isFinite() }?.let { data.put("opacity", it) }
        call.argument<Number>("fontSize")?.toDouble()?.takeIf { it.isFinite() }?.let { data.put("fontSize", it) }
        call.argument<String>("font")?.takeIf { it.isNotBlank() }?.let { data.put("font", it) }
        val payload = JSONObject().put("action", "overlay").put("data", data)
        sendServiceCommand(control, payload) { snapshot ->
            if (snapshot == null) reply.error("playback_command_failed", "原生播放服务拒绝了 overlay 命令")
            else replyState(reply, control, snapshot, withSnapshot = true)
        }
    }

    /** 服务侧纯开关类命令（`loudness` / `bluetoothLyrics`），入参都是 `data.enabled`，没有 controller 兜底。 */
    private fun toggleSettingCommand(call: MethodCall, control: MediaController, reply: ReplyOnce, action: String) {
        val enabled = call.argument<Any?>("enabled") as? Boolean
        if (enabled == null) {
            reply.error("invalid_arguments", "${call.method} 需要布尔值 enabled")
            return
        }
        val payload = JSONObject().put("action", action).put("data", JSONObject().put("enabled", enabled))
        sendServiceCommand(control, payload) { snapshot ->
            if (snapshot == null) reply.error("playback_command_failed", "原生播放服务拒绝了 $action 命令")
            else replyState(reply, control, snapshot, withSnapshot = true)
        }
    }

    /** `lyricsSync` 的返回值是 `{accepted}` 而不是快照，不能走 [replyState]；[sendServiceCommand] 原样交付 JSON。 */
    private fun lyricsSyncCommand(call: MethodCall, control: MediaController, reply: ReplyOnce) {
        val key = call.argument<String>("key")?.takeIf { it.isNotBlank() }
        val rawLines = call.argument<Any?>("lines") as? List<*>
        if (key == null || rawLines == null) {
            reply.error("invalid_arguments", "lyricsSync 需要非空 key 与 lines 数组")
            return
        }
        if (rawLines.size > MAX_LYRIC_LINES) {
            reply.error("invalid_arguments", "歌词行数超过 $MAX_LYRIC_LINES")
            return
        }
        val lines = JSONArray()
        for (row in rawLines) {
            val map = stringKeyMap(row)
            val at = map?.get("at") as? Number
            val text = map?.get("text") as? String
            if (map == null || at == null || text == null) {
                reply.error("invalid_arguments", "lines 每项需要 {at:数字, text:字符串, translation?:字符串}")
                return
            }
            val translation = map["translation"] as? String ?: ""
            lines.put(JSONObject().put("at", at.toLong()).put("text", text).put("translation", translation))
        }
        val data = JSONObject().put("key", key).put("lines", lines)
        if (call.argument<Any?>("instrumental") == true) data.put("instrumental", true)
        val payload = JSONObject().put("action", "lyricsSync").put("data", data)
        sendServiceCommand(control, payload) { result ->
            if (result == null) reply.error("playback_command_failed", "原生播放服务拒绝了 lyricsSync 命令")
            else reply.success(JSONObject().put("accepted", result.optBoolean("accepted")))
        }
    }

    private fun lyricsInvalidateCommand(call: MethodCall, control: MediaController, reply: ReplyOnce) {
        val key = call.argument<String>("key")
        if (key.isNullOrBlank()) {
            reply.error("invalid_arguments", "lyricsInvalidate 需要非空 key")
            return
        }
        val payload = JSONObject().put("action", "lyricsInvalidate").put("data", JSONObject().put("key", key))
        sendServiceCommand(control, payload) { result ->
            if (result == null) reply.error("playback_command_failed", "原生播放服务拒绝了 lyricsInvalidate 命令")
            else reply.success(JSONObject().put("accepted", result.optBoolean("accepted", true)))
        }
    }

    /** 会话命令不可用、被拒或超时都回调 null，由调用方决定退回哪条路径。 */
    private fun sendServiceCommand(control: MediaController, payload: JSONObject, onDone: (JSONObject?) -> Unit) {
        val action = payload.optString("action")
        var settled = false
        val deliver: (JSONObject?) -> Unit = { snapshot ->
            if (!settled) {
                settled = true
                if (!detached) onDone(snapshot)
            }
        }
        val request = try {
            control.sendCustomCommand(
                SessionCommand(PlaybackService.COMMAND, Bundle.EMPTY),
                Bundle().apply { putString("payload", payload.toString()) },
            )
        } catch (error: Exception) {
            Log.w(TAG, "zt_player 自定义命令发送失败：$action", error)
            deliver(null)
            return
        }
        // 服务主线程被卡住时 binder 不会回包，这里自己兜一个超时，别让 Dart 侧的 Future 无限等。
        mainHandler.postDelayed(
            {
                if (!settled) {
                    Log.w(TAG, "zt_player 自定义命令超时：$action")
                    deliver(null)
                }
            },
            COMMAND_TIMEOUT_MS,
        )
        request.addListener({
            val snapshot = try {
                val outcome = request.get()
                if (outcome.resultCode != SessionResult.RESULT_SUCCESS) null else outcome.extras?.getString("snapshot")?.let { JSONObject(it) }
            } catch (error: Exception) {
                null
            }
            if (snapshot == null && !settled) Log.w(TAG, "zt_player 自定义命令被拒绝：$action")
            deliver(snapshot)
        }, mainExecutor)
    }

    private fun buildMediaItem(item: QueueItem, uri: Uri): MediaItem {
        val metadata = MediaMetadata.Builder()
            .setTitle(item.title)
            .setArtist(item.artist)
            .setAlbumTitle(item.album)
            .setExtras(Bundle().apply { putString("track", item.trackJson().toString()) })
        if (item.durationMs > 0) metadata.setDurationMs(item.durationMs)
        if (item.coverUrl.startsWith("https://")) runCatching { metadata.setArtworkUri(Uri.parse(item.coverUrl)) }
        return MediaItem.Builder().setMediaId(item.id).setUri(uri).setMediaMetadata(metadata.build()).build()
    }

    /** 控制器还没连上时的同形状状态，方便 UI 直接归零而不是缺字段。 */
    private fun idleState(): JSONObject = JSONObject()
        .put("connected", false)
        .put("playing", false)
        .put("positionMs", 0L)
        .put("durationMs", 0L)
        .put("index", -1)
        .put("trackId", "")
        .put("title", "")
        .put("artist", "")
        .put("queueLength", 0)
        .put("buffering", false)
        .put("ended", false)
        .put("volume", 1.0)
        .put("error", "")

    private fun stateJson(control: MediaController): JSONObject {
        val rawDuration = control.duration
        val metadataDuration = control.currentMediaItem?.mediaMetadata?.durationMs ?: 0L
        val durationMs = if (rawDuration != C.TIME_UNSET && rawDuration > 0) rawDuration else metadataDuration
        val position = control.currentPosition
        return JSONObject()
            .put("connected", true)
            .put("playing", control.isPlaying)
            .put("positionMs", position.coerceAtLeast(0L))
            .put("durationMs", durationMs)
            .put("index", if (control.mediaItemCount == 0) -1 else control.currentMediaItemIndex)
            .put("trackId", control.currentMediaItem?.mediaId ?: "")
            .put("title", control.currentMediaItem?.mediaMetadata?.title?.toString() ?: "")
            .put("artist", control.currentMediaItem?.mediaMetadata?.artist?.toString() ?: "")
            .put("queueLength", control.mediaItemCount)
            .put("buffering", control.playbackState == Player.STATE_BUFFERING)
            .put("ended", control.playbackState == Player.STATE_ENDED)
            .put("volume", control.volume.toDouble())
            .put("error", control.playerError?.errorCodeName ?: "")
    }

    /** 有服务快照时用服务侧权威状态（controller 的本地副本可能还没收到回调），否则退回 controller 读数。 */
    private fun replyState(reply: ReplyOnce, control: MediaController, snapshot: JSONObject?, withSnapshot: Boolean = false) {
        val payload = if (snapshot != null) {
            runCatching { stateFromSnapshot(snapshot) }.getOrNull() ?: runCatching { stateJson(control) }.getOrNull()
        } else {
            runCatching { stateJson(control) }.getOrNull()
        }
        if (payload == null) {
            reply.error("controller_unavailable", "播放控制器已断开")
            return
        }
        if (withSnapshot && snapshot != null) payload.put("snapshot", snapshot)
        reply.success(JSONObject().put("state", payload))
    }

    /** `PlaybackService.snapshot()` 的字段名与 Tauri 版一致，这里归一到状态流的同一形状。 */
    private fun stateFromSnapshot(snapshot: JSONObject): JSONObject {
        val tracks = snapshot.optJSONArray("tracks") ?: JSONArray()
        val index = snapshot.optInt("index", -1)
        val current = tracks.optJSONObject(index) ?: JSONObject()
        val artists = current.optJSONArray("ar") ?: JSONArray()
        val names = StringBuilder()
        for (position in 0 until artists.length()) {
            val artist = artists.optJSONObject(position)?.optString("name").orEmpty()
            if (artist.isNotBlank()) {
                if (names.isNotEmpty()) names.append(" / ")
                names.append(artist)
            }
        }
        return JSONObject()
            .put("connected", true)
            .put("playing", snapshot.optBoolean("playing"))
            .put("positionMs", snapshot.optLong("anchorPosition", 0).coerceAtLeast(0L))
            .put("durationMs", snapshot.optLong("duration", 0).coerceAtLeast(0L))
            .put("index", index)
            .put("trackId", current.optString("id"))
            .put("title", current.optString("name"))
            .put("artist", names.toString())
            .put("queueLength", tracks.length())
            .put("buffering", snapshot.optBoolean("loading"))
            .put("ended", snapshot.optBoolean("ended"))
            .put("volume", snapshot.optDouble("volume", 1.0))
            .put("error", snapshot.optString("error"))
            .put("mode", snapshot.optString("mode", "list"))
            .put("revision", snapshot.optLong("revision", 0L))
    }


    // ---- 只读演示方法（本轮之前就有，保持原样）----

    private fun syncCall(call: MethodCall, reply: ReplyOnce) {
        val payload: JSONObject? = try {
            when (call.method) {
                "getVersion" -> JSONObject().put("version", VERSION)
                "lyricLookup" -> lyricLookup(call)
                "loudness" -> loudness(call)
                "playbackSnapshot" -> JSONObject().put("snapshot", NativePlaybackStore(appContext).silentSnapshot())
                "systemCapabilities" -> JSONObject().put("capabilities", AndroidSystemAdapter.describe(appContext))
                "streamResolverProbe" -> streamResolverProbe(call)
                "listeningJournal" -> JSONObject().put("journal", listeningJournalRead(call))
                "diagnosticsStatus" -> JSONObject()
                    .put("debuggable", PlaybackDiagnostics.enabled(appContext))
                    .put("serviceActive", PlaybackService.active)
                    .put("controllerConnected", controller?.isConnected == true)
                else -> null
            }
        } catch (error: Exception) {
            Log.w(TAG, "zt_player ${call.method} 失败", error)
            reply.error("zt_player_error", error.message, Log.getStackTraceString(error))
            return
        }
        if (payload == null) {
            reply.error("unknown_method", "未实现的方法：${call.method}")
            return
        }
        reply.success(payload)
    }

    private fun lyricLookup(call: MethodCall): JSONObject {
        val lines = NativeLyricTimeline.parse(call.argument<String>("raw") ?: "")
        val position = call.argument<Number>("positionMs")?.toLong() ?: 0L
        val rows = JSONArray()
        for (line in lines) {
            rows.put(JSONObject().put("at", line.at).put("text", line.text).put("translation", line.translation))
        }
        return JSONObject().put("lines", rows).put("index", NativeLyricTimeline.indexAt(lines, position))
    }

    /** 音源解析的纯本地逻辑演示：跨源 ID 匹配 + 音源基址白名单校验，全程不发网络请求。 */
    private fun streamResolverProbe(call: MethodCall): JSONObject {
        val resolver = StreamResolver(appContext)
        val cross = resolver.crossSource(call.argument<String>("id") ?: "", call.argument<String>("choice") ?: "")
        val validatedBase = runCatching { StreamResolver.validatedBase(call.argument<String>("base") ?: "") }.getOrNull()
        return JSONObject()
            .put("cross", cross != null)
            .put("crossUri", cross?.uri?.toString().orEmpty())
            .put("validatedBase", validatedBase ?: JSONObject.NULL)
    }

    /** 只读本地听歌日志（SQLite）；服务跑起来后由 PlaybackService 的采样写入。 */
    private fun listeningJournalRead(call: MethodCall): JSONObject {
        val cursor = call.argument<Number>("cursor")?.toLong() ?: 0L
        val journal = ListeningJournal(appContext)
        try {
            return journal.read(cursor)
        } finally {
            journal.close()
        }
    }

    private fun loudness(call: MethodCall): JSONObject {
        val gain = call.argument<Number>("gain")?.toDouble()
        val peak = call.argument<Number>("peak")?.toDouble()
        val attenuation = Loudness.attenuationDb(gain, peak)
        val out = JSONObject().put("factor", Loudness.factor(gain).toDouble())
        // 元数据不合法时 attenuationDb 缺字段，Dart 侧读成 null。
        if (attenuation != null) out.put("attenuationDb", attenuation)
        return out
    }

    // ---- 入参解析 ----

    /** 解析失败返回 null（区别于空队列），由调用方回 `invalid_arguments`。 */
    private fun parseQueue(raw: Any?): List<QueueItem>? {
        val rows = raw as? List<*> ?: return null
        if (rows.size > MAX_QUEUE_SIZE) return null
        val items = ArrayList<QueueItem>(rows.size)
        for (row in rows) {
            val map = stringKeyMap(row) ?: return null
            val id = map["id"]?.toString()?.takeIf { it.isNotBlank() && it.length <= MAX_ID_LENGTH } ?: return null
            val url = map["url"]?.toString().orEmpty()
            val parsed = parseUri(url)
            val sessionUri = parsed?.takeIf { it.scheme == SCHEME_ZTMUSIC && it.host in SESSION_HOSTS }
            val directUri = parsed?.takeIf { it.scheme != SCHEME_ZTMUSIC && isDirectPlayable(it) }
            val mediaUri = directUri ?: sessionUri ?: parseUri("$SCHEME_ZTMUSIC://song/$id")
            items.add(
                QueueItem(
                    id = id,
                    title = map["title"]?.toString().orEmpty(),
                    artist = map["artist"]?.toString().orEmpty(),
                    album = map["album"]?.toString().orEmpty(),
                    coverUrl = map["coverUrl"]?.toString().orEmpty(),
                    durationMs = (map["durationMs"] as? Number)?.toLong()?.takeIf { it >= 0 } ?: 0L,
                    headers = stringMap(map["headers"]),
                    sessionUri = sessionUri,
                    directUri = directUri,
                    mediaUri = mediaUri,
                )
            )
        }
        return items
    }

    private fun stringKeyMap(row: Any?): Map<String, Any?>? {
        val map = row as? Map<*, *> ?: return null
        val out = LinkedHashMap<String, Any?>(map.size)
        for ((key, value) in map) {
            val name = key as? String ?: return null
            out[name] = value
        }
        return out
    }

    private fun stringMap(raw: Any?): Map<String, String> {
        val map = raw as? Map<*, *> ?: return emptyMap()
        val out = LinkedHashMap<String, String>(map.size)
        for ((key, value) in map) {
            val name = key as? String ?: continue
            val text = value?.toString() ?: continue
            out[name] = text
        }
        return out
    }

    private fun parseUri(value: String): Uri? =
        if (value.isBlank()) null else runCatching { Uri.parse(value.trim()) }.getOrNull()

    private fun isDirectPlayable(uri: Uri): Boolean {
        if (uri.userInfo != null) return false
        return when (uri.scheme) {
            "http", "https" -> !uri.host.isNullOrEmpty()
            "file" -> !uri.path.isNullOrEmpty()
            "content" -> !uri.authority.isNullOrEmpty()
            else -> false
        }
    }

    private companion object {
        const val CHANNEL = "com.zheting.zt_player/methods"
        const val STATE_CHANNEL = "com.zheting.zt_player/state"
        const val VERSION = "0.1.0"
        const val TAG = "ZtPlayerPlugin"
        const val SCHEME_ZTMUSIC = "ztmusic"
        const val MAX_ID_LENGTH = 256
        const val MAX_QUEUE_SIZE = 5000
        const val MAX_TRACKS_BYTES = 192 * 1024
        const val STATE_TICK_MS = 1000L
        const val CONNECT_TIMEOUT_MS = 6000L
        const val COMMAND_TIMEOUT_MS = 8000L
        val SESSION_HOSTS = setOf("song", "bili", "local")
        val MODES = setOf("list", "shuffle", "repeat")
        val QUALITIES = setOf("standard", "higher", "exhigh", "lossless")
        val TOKEN_PATTERN = Regex("[a-zA-Z0-9-]{1,80}")
        val RESOLVER_KEYS = listOf("base", "cookie", "quality")
        const val MAX_LYRIC_LINES = 6000
    }
}
