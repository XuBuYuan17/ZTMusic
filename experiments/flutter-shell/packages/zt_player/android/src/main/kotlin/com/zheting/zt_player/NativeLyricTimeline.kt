package com.zheting.zt_player

// 移植自 plugins/tauri-plugin-zt-player/android/src/main/java/NativeLyricTimeline.kt，只改了包名。

internal data class NativeLyricLine(val at: Long, val text: String, val translation: String = "")

internal object NativeLyricTimeline {
    fun indexAt(lines: List<NativeLyricLine>, position: Long): Int {
        var lo = 0
        var hi = lines.size
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (lines[mid].at <= position) lo = mid + 1 else hi = mid
        }
        return lo - 1
    }

    private val tag = Regex("\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]")
    fun parse(raw: String): List<NativeLyricLine> = raw.lineSequence().flatMap { source ->
        val text = source.replace(Regex("\\[[^]]*\\]"), "").trim()
        if (text.isEmpty()) emptySequence() else tag.findAll(source).mapNotNull { match ->
            val minutes = match.groupValues[1].toLongOrNull() ?: return@mapNotNull null
            val seconds = match.groupValues[2].toDoubleOrNull() ?: return@mapNotNull null
            if (minutes > 1440 || seconds !in 0.0..60.0) null
            else NativeLyricLine(minutes * 60000 + (seconds * 1000).toLong(), text)
        }
    }.sortedBy { it.at }.take(6000).toList()
}
