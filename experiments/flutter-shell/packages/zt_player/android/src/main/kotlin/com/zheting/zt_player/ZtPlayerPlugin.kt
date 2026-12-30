package com.zheting.zt_player

import android.content.Context
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Android 原生能力的 Flutter 入口。
 *
 * 通道约定（Dart 侧见 `lib/zt_player.dart`）：入参是 Map，返回值统一是 JSON 字符串，
 * 成功带 `ok: true`，未实现或异常走 `result.error`，由 Dart 侧降级为 null。
 * 选 JSON 字符串而不是标准 MessageCodec 的 Map，是为了跟 `zt_core` 的 FFI 约定一致，
 * 后续移植 Media3 那批大对象时不用再改通道协议。
 */
class ZtPlayerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var appContext: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val payload: JSONObject? = try {
            when (call.method) {
                "getVersion" -> JSONObject().put("version", VERSION)
                "lyricLookup" -> lyricLookup(call)
                "loudness" -> loudness(call)
                // 只读检查点，不写：写入要等 PlaybackService 一起移植。
                "playbackSnapshot" -> JSONObject().put("snapshot", NativePlaybackStore(appContext).silentSnapshot())
                else -> null
            }
        } catch (error: Exception) {
            Log.w(TAG, "zt_player ${call.method} 失败", error)
            result.error("zt_player_error", error.message, Log.getStackTraceString(error))
            return
        }
        if (payload == null) {
            result.error("unknown_method", "未实现的方法：${call.method}", null)
            return
        }
        result.success(payload.put("ok", true).toString())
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

    private fun loudness(call: MethodCall): JSONObject {
        val gain = call.argument<Number>("gain")?.toDouble()
        val peak = call.argument<Number>("peak")?.toDouble()
        val attenuation = Loudness.attenuationDb(gain, peak)
        val out = JSONObject().put("factor", Loudness.factor(gain).toDouble())
        // 元数据不合法时 attenuationDb 缺字段，Dart 侧读成 null。
        if (attenuation != null) out.put("attenuationDb", attenuation)
        return out
    }

    private companion object {
        const val CHANNEL = "com.zheting.zt_player/methods"
        const val VERSION = "0.1.0"
        const val TAG = "ZtPlayerPlugin"
    }
}
