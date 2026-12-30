// 移植自 plugins/tauri-plugin-zt-player/android/src/main/java/NativeLyricsRepository.kt，只改了包名。
package com.zheting.zt_player

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.Future

/** One service-owned lyric cache for every system output. All state is main-thread confined. */
internal class NativeLyricsRepository(context: Context, private val resolver: StreamResolver) {
    companion object {
        private const val MAX_ENTRIES = 12
        private const val MAX_BYTES = 192 * 1024
        private const val MAX_CACHE_BYTES = 512 * 1024
        private const val DAY = 24 * 60 * 60 * 1000L
        fun key(item: MediaItem?): String {
            if (item == null) return ""
            val source = runCatching { JSONObject(item.mediaMetadata.extras?.getString("track") ?: "{}").optString("source") }.getOrDefault("")
            val kind = if (source in setOf("bilibili", "local", "webdav")) source else "netease"
            return "$kind:${item.mediaId}"
        }
        fun canonicalTitle(item: MediaItem?): String = runCatching {
            JSONObject(item?.mediaMetadata?.extras?.getString("track") ?: "{}").optString("name")
        }.getOrDefault("").ifBlank { item?.mediaMetadata?.title?.toString().orEmpty() }
    }
    private data class Entry(val lines: List<NativeLyricLine>, val expires: Long, val authoritative: Boolean)
    private data class Retry(val count: Int, val next: Long)
    private val prefs by lazy { context.getSharedPreferences("native-lyrics-v1", Context.MODE_PRIVATE) }
    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val cache = LinkedHashMap<String, Entry>(16, 0.75f, true)
    private val retries = mutableMapOf<String, Retry>()
    private var currentKey = ""
    private var generation = 0L
    private var inFlight = false
    private var request: Future<*>? = null
    private var loaded = false
    private var closed = false

    private fun loadCache() {
        if (loaded) return
        loaded = true
        runCatching {
            val stored = JSONArray(prefs.getString("entries", "[]"))
            for (i in (0 until minOf(stored.length(), MAX_ENTRIES)).reversed()) {
                val row = stored.getJSONObject(i)
                val expires = row.getLong("expires")
                if (expires > System.currentTimeMillis()) cache[row.getString("key")] =
                    Entry(decode(row.getJSONArray("lines")), expires, row.optBoolean("authoritative"))
            }
        }.onFailure { cache.clear() }
    }

    private fun decode(rows: JSONArray): List<NativeLyricLine> {
        require(rows.length() <= 6000)
        return (0 until rows.length()).map { i ->
            val row = rows.getJSONObject(i)
            val at = row.getLong("at")
            val text = row.getString("text")
            val translation = row.optString("translation")
            require(at in -30_000L..86_400_000L && text.length <= 2000 && translation.length <= 2000)
            NativeLyricLine(at, text, translation)
        }.filter { it.text.isNotBlank() }.sortedBy { it.at }
    }

    private fun encode(lines: List<NativeLyricLine>) = JSONArray().apply {
        lines.forEach { put(JSONObject().put("at", it.at).put("text", it.text).put("translation", it.translation)) }
    }

    private fun store(key: String, entry: Entry) {
        cache[key] = entry
        while (cache.size > MAX_ENTRIES) cache.remove(cache.keys.first())
        persist()
    }

    private fun persist() {
        val rows = JSONArray()
        var bytes = 2
        for ((k, value) in cache.entries.toList().asReversed()) {
            val row = JSONObject().put("key", k).put("expires", value.expires)
                .put("authoritative", value.authoritative).put("lines", encode(value.lines))
            val size = row.toString().toByteArray(Charsets.UTF_8).size
            if (size <= MAX_BYTES && bytes + size + 1 <= MAX_CACHE_BYTES) {
                rows.put(row); bytes += size + 1
            }
        }
        prefs.edit().putString("entries", rows.toString()).apply()
    }

    private fun cancelFallback() {
        generation++; inFlight = false
        request?.cancel(true); request = null
    }

    /** Frontend result wins over an in-flight native fallback. Reject a late result from another song. */
    fun accept(player: Player, data: JSONObject): Boolean {
        val key = data.getString("key")
        if (closed || key.isEmpty() || key != Companion.key(player.currentMediaItem)) return false
        loadCache()
        require(data.toString().toByteArray(Charsets.UTF_8).size <= MAX_BYTES)
        val lines = decode(data.getJSONArray("lines"))
        if (lines.isEmpty() && !data.optBoolean("instrumental")) return true
        if (currentKey == key) cancelFallback()
        retries.remove(key)
        store(key, Entry(lines, System.currentTimeMillis() + 30 * DAY, true))
        Log.d("ZTMusic", "[NativeLyrics] shared result accepted lines=${lines.size}")
        return true
    }

    fun invalidate(player: Player, key: String) {
        if (closed || key != Companion.key(player.currentMediaItem)) return
        loadCache()
        cancelFallback()
        cache.remove(key)
        retries.remove(key)
        persist()
    }

    fun lines(player: Player): List<NativeLyricLine> {
        if (closed) return emptyList()
        val key = key(player.currentMediaItem)
        if (key != currentKey) {
            currentKey = key
            cancelFallback()
            retries.clear()
        }
        if (key.isEmpty()) return emptyList()
        loadCache()
        cache[key]?.takeIf { it.expires > System.currentTimeMillis() }?.let { return it.lines }
        if (!player.isPlaying || inFlight || !key.matches(Regex("netease:[1-9][0-9]{0,18}"))) return emptyList()
        val retry = retries[key]
        if (retry != null && (retry.count >= 3 || SystemClock.elapsedRealtime() < retry.next)) return emptyList()
        val version = generation
        inFlight = true
        request = executor.submit {
            val result = runCatching {
                val response = resolver.request("/lyric", JSONObject().put("id", key.substringAfter(':')).put("lv", -1))
                check(response.optInt("code", 200) == 200) { "Lyric API rejected request" }
                val translated = NativeLyricTimeline.parse(response.optJSONObject("tlyric")?.optString("lyric").orEmpty()).associateBy { it.at }
                NativeLyricTimeline.parse(response.optJSONObject("lrc")?.optString("lyric").orEmpty())
                    .map { it.copy(translation = translated[it.at]?.text.orEmpty()) }
            }
            handler.post {
                if (closed || version != generation || currentKey != key) return@post
                inFlight = false
                request = null
                val found = result.getOrNull()
                if (found != null) {
                    store(key, Entry(found, System.currentTimeMillis() + if (found.isEmpty()) 5 * 60_000L else DAY, false))
                    retries.remove(key)
                    Log.d("ZTMusic", "[NativeLyrics] fallback ready lines=${found.size}")
                } else {
                    val count = (retry?.count ?: 0) + 1
                    retries[key] = Retry(count, SystemClock.elapsedRealtime() + (2000L shl (count - 1)))
                    Log.d("ZTMusic", "[NativeLyrics] fallback unavailable attempt=$count")
                }
            }
        }
        return emptyList()
    }

    fun close() {
        closed = true; cancelFallback()
        handler.removeCallbacksAndMessages(null)
        executor.shutdownNow()
    }
}
