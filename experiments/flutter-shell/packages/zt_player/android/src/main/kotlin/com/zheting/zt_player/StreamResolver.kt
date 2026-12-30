// 移植自 plugins/tauri-plugin-zt-player/android/src/main/java/StreamResolver.kt，只改了包名。
package com.zheting.zt_player

import android.content.Context
import android.net.Uri
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.ResolvingDataSource
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicLong

class StreamResolver(private val context: Context, private val onResolved: (String, Double?, Long) -> Unit = { _, _, _ -> }) : ResolvingDataSource.Resolver {
    companion object {
        /**
         * B 站 CDN 按 UA 鉴权：非浏览器 UA（包括 "ZTMusic Android"）即使带对 Referer 也回 403，
         * 所以播放器工厂统一用浏览器 UA。`userAgent` 是最后写入的，会盖掉 DataSpec 里的同名头。
         */
        internal const val BROWSER_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        /** B 站 CDN 校验 UA + Referer；只用于 B 站音轨请求 */
        private val BILLI_HEADERS = mapOf(
            "User-Agent" to BROWSER_UA,
            "Referer" to "https://www.bilibili.com/",
        )
        internal fun validatedBase(value: String): String {
            val uri = Uri.parse(value)
            require(uri.scheme == "https" && uri.userInfo == null && uri.port == -1)
            require(uri.host in setOf("music.xubuyuan.top", "music.163.com", "interface.music.163.com", "interface3.music.163.com"))
            return uri.toString().trimEnd('/')
        }
    }
    @Volatile var base = "https://music.xubuyuan.top"
    @Volatile var cookie = ""
    @Volatile var quality = "standard"
    private data class CachedSource(val uri: Uri, val timestamp: Long, val attenuationDb: Double?)
    private val cache = LinkedHashMap<String, CachedSource>()
    private val attemptsUsed = mutableMapOf<String, Int>()
    private val generation = AtomicLong()
    // Resolved URLs are session-only, never written into the persisted queue or snapshot.
    data class ManualSource(val id: String, val choice: String, val uri: Uri, val attenuationDb: Double?)
    @Volatile var manualSource: ManualSource? = null
        private set

    private val bindingPrefs = context.getSharedPreferences("track-source-bindings", Context.MODE_PRIVATE)
    private val ignoredBindings = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()

    /** Only stable provider IDs cross the native boundary; no expiring URL is persisted. */
    fun crossSource(id: String, choice: String): ManualSource? {
        val isSong = id.matches(Regex("[1-9][0-9]{0,18}"))
        val isBili = id.matches(Regex("BV[0-9A-Za-z]{10}"))
        val uri = when {
            isSong && choice.matches(Regex("bilibili:BV[0-9A-Za-z]{10}")) -> "ztmusic://bili/" + choice.substringAfter(':')
            isBili && choice.matches(Regex("netease:[1-9][0-9]{0,18}")) -> "ztmusic://song/" + choice.substringAfter(':')
            else -> return null
        }
        return ManualSource(id, choice, Uri.parse(uri), null)
    }

    fun rememberBinding(id: String, choice: String) {
        require(choice == "auto" || crossSource(id, choice) != null)
        val editor = bindingPrefs.edit()
        if (choice == "auto") editor.remove(id)
        else {
            if (!bindingPrefs.contains(id) && bindingPrefs.all.size >= 512) bindingPrefs.all.keys.firstOrNull()?.let { editor.remove(it) }
            editor.putString(id, choice)
        }
        editor.apply()
    }

    fun ignoreBinding(id: String) { ignoredBindings.add(id) }
    fun allowBindings() { ignoredBindings.clear() }
    fun allowBinding(id: String) { ignoredBindings.remove(id) }
    fun effectiveSource(id: String): ManualSource? {
        manualSource?.takeIf { it.id == id }?.let { return it }
        if (id in ignoredBindings) return null
        return crossSource(id, bindingPrefs.getString(id, "") ?: "")
    }

    fun selectSource(source: ManualSource?, level: String) {
        require(level in setOf("standard", "higher", "exhigh", "lossless"))
        synchronized(cache) {
            generation.incrementAndGet()
            manualSource = source
            quality = level
            cache.clear()
            attemptsUsed.clear()
        }
    }

    fun clearManualSource() {
        if (manualSource != null) selectSource(null, quality)
    }
    fun isCurrent(version: Long): Boolean = generation.get() == version
    fun cachedAttenuation(id: String): Double? = synchronized(cache) {
        cache[id]?.takeIf { System.currentTimeMillis() - it.timestamp < 60000 }?.attenuationDb
    }
    fun rejectCurrent(id: String): Boolean = synchronized(cache) {
        generation.incrementAndGet()
        cache.remove(id)
        val next = (attemptsUsed[id] ?: 0) + 1
        attemptsUsed[id] = next
        next < 5
    }

    fun configure(data: JSONObject) {
        generation.incrementAndGet()
        base = validatedBase(data.optString("base", base))
        cookie = data.optString("cookie", "")
        quality = data.optString("quality", "standard").takeIf { it in setOf("standard", "higher", "exhigh", "lossless") } ?: "standard"
        synchronized(cache) { cache.clear(); attemptsUsed.clear() }
    }

    /** B 站接口要 UA + Referer，缺了会 412 或空数据 */
    private fun biliRequest(address: String): JSONObject {
        val connection = URL(address).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 8000; connection.readTimeout = 8000
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Mobile Safari/537.36")
            connection.setRequestProperty("Referer", "https://www.bilibili.com/")
            if (connection.responseCode != 200) throw IOException("Bilibili API request failed")
            val bytes = connection.inputStream.use { input ->
                val output = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) { val count = input.read(buffer); if (count < 0) break; output.write(buffer, 0, count); if (output.size() > 2 * 1024 * 1024) throw IOException("Bilibili API response too large") }
                output.toByteArray()
            }
            return JSONObject(String(bytes, Charsets.UTF_8))
        } finally { connection.disconnect() }
    }

    /**
     * B 站音轨：先 /view 拿 cid，再 /playurl 挑一条 mp4a 音轨。
     * 原生播放器访问不到 WebView 的 biliaudio.localhost 自定义协议，所以这里直接解 CDN 直链。
     *
     * UA + Referer 只挂在 B 站这条链上（DataSpec 级请求头）：CDN 缺任一项直接 403，
     * 而全局设默认头会波及网易云音源，两边要求并不一样。
     */
    private fun resolveBilibili(dataSpec: DataSpec, bvid: String): DataSpec {
        if (!bvid.matches(Regex("BV[0-9A-Za-z]{10}"))) throw IOException("Invalid bilibili track")
        val view = biliRequest("https://api.bilibili.com/x/web-interface/view?bvid=$bvid")
        if (view.optInt("code", -1) != 0) throw IOException("Bilibili video unavailable code=${view.optInt("code", -1)}")
        val cid = view.optJSONObject("data")?.optLong("cid", 0) ?: 0L
        if (cid <= 0L) throw IOException("Bilibili video has no cid")
        val play = biliRequest("https://api.bilibili.com/x/player/playurl?bvid=$bvid&cid=$cid&fnval=16&fourk=1")
        if (play.optInt("code", -1) != 0) throw IOException("Bilibili playurl unavailable code=${play.optInt("code", -1)}")
        val audio = play.optJSONObject("data")?.optJSONObject("dash")?.optJSONArray("audio") ?: throw IOException("Bilibili has no audio stream")
        val candidates = (0 until audio.length()).mapNotNull { audio.optJSONObject(it) }.sortedByDescending { it.optLong("bandwidth", 0) }
        val preferred = candidates.filter { item ->
            val codecs = item.optString("codecs").lowercase()
            item.optInt("id", 0) in listOf(30216, 30232, 30280) || codecs.contains("mp4a")
        }.ifEmpty { candidates }
        for (item in preferred) {
            val raw = item.optString("baseUrl").ifEmpty { item.optString("base_url") }
            val uri = Uri.parse(if (raw.startsWith("http://")) "https://" + raw.substring(7) else raw)
            if (uri.scheme == "https" && !uri.host.isNullOrEmpty() && uri.userInfo == null) {
                return dataSpec.withUri(uri).withRequestHeaders(BILLI_HEADERS)
            }
        }
        throw IOException("Bilibili audio url missing")
    }

    fun request(path: String, parameters: JSONObject): JSONObject {
        val address = Uri.parse(base + path).buildUpon()
        parameters.keys().forEach { key -> address.appendQueryParameter(key, parameters.optString(key)) }
        if (cookie.isNotEmpty()) address.appendQueryParameter("cookie", cookie)
        val connection = URL(address.build().toString()).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 8000; connection.readTimeout = 8000
            connection.instanceFollowRedirects = false
            if (connection.responseCode != 200) throw IOException("Music API request failed")
            val bytes = connection.inputStream.use { input ->
                val output = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) { val count = input.read(buffer); if (count < 0) break; output.write(buffer, 0, count); if (output.size() > 2 * 1024 * 1024) throw IOException("Music API response too large") }
                output.toByteArray()
            }
            return JSONObject(String(bytes, Charsets.UTF_8))
        } finally { connection.disconnect() }
    }

    private fun resolveCrossSource(dataSpec: DataSpec, source: ManualSource, version: Long): DataSpec {
        val target = source.uri.lastPathSegment ?: throw IOException("Missing bound track")
        if (source.uri.host == "bili") {
            val resolved = resolveBilibili(dataSpec, target)
            onResolved(source.id, null, version)
            return resolved
        }
        // A selected NetEase recording must use the exact ID and original stream; never search or substitute.
        for (level in listOf(quality, "standard").distinct()) {
            try {
                val response = request("/song/url/v1", JSONObject().put("id", target).put("level", level))
                val item = response.optJSONArray("data")?.optJSONObject(0) ?: response.optJSONObject("data") ?: continue
                if (item.optJSONObject("freeTrialInfo") != null) continue
                val raw = item.optString("url")
                val uri = Uri.parse(if (raw.startsWith("http://")) "https://" + raw.substring(7) else raw)
                if (uri.scheme != "https" || uri.host.isNullOrEmpty() || uri.userInfo != null) continue
                val gain = (item.opt("gain") as? Number)?.toDouble()
                val peak = (item.opt("peak") as? Number)?.toDouble()
                onResolved(source.id, Loudness.attenuationDb(gain, peak), version)
                return dataSpec.withUri(uri)
            } catch (_: IOException) { /* Try standard quality for the same recording. */ }
        }
        throw IOException("Bound recording unavailable")
    }

    override fun resolveDataSpec(dataSpec: DataSpec): DataSpec {
        val uri = dataSpec.uri
        if (uri.scheme != "ztmusic") return dataSpec
        val id = uri.lastPathSegment ?: throw IOException("Missing track")
        val version = generation.get()
        if (uri.host == "local") {
            require(id.matches(Regex("[a-f0-9]{64}")))
            val file = File(context.filesDir, "native-audio/$id")
            if (!file.isFile) throw IOException("Local track is not yet available in native storage")
            return dataSpec.withUri(Uri.fromFile(file))
        }
        effectiveSource(id)?.let {
            if (it.uri.scheme == "ztmusic") return resolveCrossSource(dataSpec, it, version)
            onResolved(id, it.attenuationDb, version)
            return dataSpec.withUri(it.uri)
        }
        if (uri.host == "bili") return resolveBilibili(dataSpec, id)
        // 旧队列持久化的是 ztmusic://song/<BV 号>，这里按 BV 号兜底，避免升级后老队列仍走网易云分支
        if (!id.matches(Regex("[1-9][0-9]{0,18}"))) {
            if (id.matches(Regex("BV[0-9A-Za-z]{10}"))) return resolveBilibili(dataSpec, id)
            throw IOException("Invalid online track")
        }
        synchronized(cache) { cache[id]?.takeIf { System.currentTimeMillis() - it.timestamp < 60000 }?.let { onResolved(id, it.attenuationDb, version); return dataSpec.withUri(it.uri) } }
        val attempts = listOf(
            "/song/url/v1" to JSONObject().put("id", id).put("level", quality),
            "/song/url/v1" to JSONObject().put("id", id).put("level", "standard"),
            "/song/url/v1" to JSONObject().put("id", id).put("level", "standard").put("unblock", "true"),
            "/song/url/match" to JSONObject().put("id", id),
            "/song/url" to JSONObject().put("id", id).put("br", 128000)
        )
        val first = synchronized(cache) { attemptsUsed[id] ?: 0 }
        for (index in first until attempts.size) {
            val (path, params) = attempts[index]
            try {
                val response = request(path, params)
                val item = response.optJSONArray("data")?.optJSONObject(0) ?: response.optJSONObject("data") ?: response
                val raw = item.optString("url")
                if (raw.isEmpty() || item.optJSONObject("freeTrialInfo") != null) continue
                val resolved = Uri.parse(if (raw.startsWith("http://")) "https://" + raw.substring(7) else raw)
                if (resolved.scheme != "https" || resolved.host.isNullOrEmpty() || resolved.userInfo != null) continue
                val gain = item.opt("gain") as? Number
                val peak = item.opt("peak") as? Number
                val attenuation = if (index < 2) Loudness.attenuationDb(gain?.toDouble(), peak?.toDouble()) else null
                synchronized(cache) { if (isCurrent(version)) { attemptsUsed[id] = index; cache[id] = CachedSource(resolved, System.currentTimeMillis(), attenuation); while (cache.size > 24) { val oldest = cache.keys.first(); cache.remove(oldest); attemptsUsed.remove(oldest) } } }
                onResolved(id, attenuation, version)
                return dataSpec.withUri(resolved)
            } catch (_: IOException) { /* Try the next supported source without logging URLs or cookies. */ }
        }
        throw IOException("No playable source for this track")
    }
}
