package `in`.qt.qt_music_player

import android.app.Activity
import android.content.Intent
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.speech.RecognizerIntent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.roundToInt

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val CHANNEL = "in.qt.qt_music_player/platform"
        private const val REQ_PICK_IMAGE = 7401
        private const val REQ_VOICE_SEARCH = 7402
    }

    private var pendingImageResult: MethodChannel.Result? = null
    private var pendingVoiceResult: MethodChannel.Result? = null
    private var attachedSessionId: Int = 0
    private var equalizerEffect: Equalizer? = null
    private var bassBoostEffect: BassBoost? = null
    private var virtualizerEffect: Virtualizer? = null
    private var loudnessEffect: LoudnessEnhancer? = null

    private fun releaseAudioEffects() {
        try { equalizerEffect?.release() } catch (_: Exception) {}
        try { bassBoostEffect?.release() } catch (_: Exception) {}
        try { virtualizerEffect?.release() } catch (_: Exception) {}
        try { loudnessEffect?.release() } catch (_: Exception) {}
        equalizerEffect = null
        bassBoostEffect = null
        virtualizerEffect = null
        loudnessEffect = null
        attachedSessionId = 0
    }

    private fun ensureEffectsAttached(sessionId: Int) {
        if (sessionId <= 0) return
        if (attachedSessionId == sessionId && equalizerEffect != null) return
        releaseAudioEffects()
        attachedSessionId = sessionId
        try { equalizerEffect = Equalizer(0, sessionId) } catch (_: Exception) {}
        try { bassBoostEffect = BassBoost(0, sessionId) } catch (_: Exception) {}
        try { virtualizerEffect = Virtualizer(0, sessionId) } catch (_: Exception) {}
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
            try { loudnessEffect = LoudnessEnhancer(sessionId) } catch (_: Exception) {}
        }
    }

    private fun syncAudioEffects(
        sessionId: Int,
        enabled: Boolean,
        bandLevelsDb: List<Double>,
        bandFreqsHz: List<Int>,
        preampDb: Double,
        bassEnabled: Boolean,
        bassStrength: Int,
        virtualizerEnabled: Boolean,
        virtualizerStrength: Int,
        loudnessEnabled: Boolean,
        loudnessGainMb: Int
    ): Map<String, Any> {
        ensureEffectsAttached(sessionId)

        var eqApplied = false
        equalizerEffect?.let { eq ->
            try {
                eq.enabled = enabled
                if (enabled && bandLevelsDb.isNotEmpty() && bandFreqsHz.isNotEmpty()) {
                    val range = eq.bandLevelRange
                    val minMb = range[0].toInt()
                    val maxMb = range[1].toInt()
                    val numBands = eq.numberOfBands.toInt()
                    for (i in 0 until numBands) {
                        val centerHz = (eq.getCenterFreq(i.toShort()) / 1000.0).coerceAtLeast(20.0)
                        var nearestIdx = 0
                        var bestDist = Double.MAX_VALUE
                        for (u in bandFreqsHz.indices) {
                            val uiHz = bandFreqsHz[u].toDouble().coerceAtLeast(20.0)
                            val dist = abs(ln(centerHz) - ln(uiHz))
                            if (dist < bestDist) {
                                bestDist = dist
                                nearestIdx = u
                            }
                        }
                        val uiDb = bandLevelsDb[nearestIdx.coerceIn(0, bandLevelsDb.lastIndex)] + preampDb
                        val mb = (uiDb * 100.0).roundToInt().coerceIn(minMb, maxMb)
                        eq.setBandLevel(i.toShort(), mb.toShort())
                    }
                }
                eqApplied = true
            } catch (_: Exception) {}
        }

        bassBoostEffect?.let { bass ->
            try {
                val active = enabled && bassEnabled && bassStrength > 0
                bass.enabled = active
                if (active && bass.strengthSupported) {
                    bass.setStrength(bassStrength.coerceIn(0, 1000).toShort())
                }
            } catch (_: Exception) {}
        }

        virtualizerEffect?.let { virt ->
            try {
                val active = enabled && virtualizerEnabled && virtualizerStrength > 0
                virt.enabled = active
                if (active && virt.strengthSupported) {
                    virt.setStrength(virtualizerStrength.coerceIn(0, 1000).toShort())
                }
            } catch (_: Exception) {}
        }

        loudnessEffect?.let { loud ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                try {
                    val active = enabled && loudnessEnabled && loudnessGainMb > 0
                    loud.enabled = active
                    if (active) {
                        loud.setTargetGain(loudnessGainMb.coerceIn(0, 1500))
                    }
                } catch (_: Exception) {}
            }
        }

        return mapOf(
            "attached" to eqApplied,
            "sessionId" to attachedSessionId,
            "hwBands" to (equalizerEffect?.numberOfBands?.toInt() ?: 0)
        )
    }

    override fun onDestroy() {
        releaseAudioEffects()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickProfileImage" -> {
                        if (pendingImageResult != null) {
                            pendingImageResult?.success(null)
                            pendingImageResult = null
                        }
                        pendingImageResult = result
                        try {
                            val pickerIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                                    type = "image/*"
                                }
                            } else {
                                Intent(Intent.ACTION_GET_CONTENT).apply {
                                    type = "image/*"
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                }
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(
                                Intent.createChooser(pickerIntent, "Select Profile Photo"),
                                REQ_PICK_IMAGE
                            )
                        } catch (e: Exception) {
                            val fallbackIntent = Intent(Intent.ACTION_GET_CONTENT).apply {
                                type = "image/*"
                                addCategory(Intent.CATEGORY_OPENABLE)
                            }
                            try {
                                @Suppress("DEPRECATION")
                                startActivityForResult(fallbackIntent, REQ_PICK_IMAGE)
                            } catch (err: Exception) {
                                pendingImageResult = null
                                result.success(null)
                            }
                        }
                    }
                    "startVoiceSearch" -> {
                        if (pendingVoiceResult != null) {
                            pendingVoiceResult?.success(null)
                            pendingVoiceResult = null
                        }
                        pendingVoiceResult = result
                        try {
                            val prompt = call.argument<String>("prompt") ?: "Say a song, artist, or playlist"
                            val voiceIntent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                                putExtra(
                                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                                )
                                putExtra(RecognizerIntent.EXTRA_PROMPT, prompt)
                                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(voiceIntent, REQ_VOICE_SEARCH)
                        } catch (e: Exception) {
                            pendingVoiceResult = null
                            result.success(null)
                        }
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (url.isNotEmpty()) {
                            try {
                                val viewIntent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                                viewIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(viewIntent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    "syncAudioEffects" -> {
                        val sessionId = call.argument<Int>("sessionId") ?: 0
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        val bandLevelsRaw = call.argument<List<Number>>("bandLevelsDb") ?: emptyList()
                        val bandLevels = bandLevelsRaw.map { it.toDouble() }
                        val bandFreqsRaw = call.argument<List<Number>>("bandFreqsHz") ?: emptyList()
                        val bandFreqs = bandFreqsRaw.map { it.toInt() }
                        val preampDb = (call.argument<Number>("preampDb") ?: 0.0).toDouble()
                        val bassEnabled = call.argument<Boolean>("bassEnabled") ?: false
                        val bassStrength = (call.argument<Number>("bassStrength") ?: 0).toInt()
                        val virtualizerEnabled = call.argument<Boolean>("virtualizerEnabled") ?: false
                        val virtualizerStrength = (call.argument<Number>("virtualizerStrength") ?: 0).toInt()
                        val loudnessEnabled = call.argument<Boolean>("loudnessEnabled") ?: false
                        val loudnessGainMb = (call.argument<Number>("loudnessGainMb") ?: 0).toInt()

                        val status = syncAudioEffects(
                            sessionId = sessionId,
                            enabled = enabled,
                            bandLevelsDb = bandLevels,
                            bandFreqsHz = bandFreqs,
                            preampDb = preampDb,
                            bassEnabled = bassEnabled,
                            bassStrength = bassStrength,
                            virtualizerEnabled = virtualizerEnabled,
                            virtualizerStrength = virtualizerStrength,
                            loudnessEnabled = loudnessEnabled,
                            loudnessGainMb = loudnessGainMb
                        )
                        result.success(status)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_VOICE_SEARCH) {
            val res = pendingVoiceResult
            pendingVoiceResult = null
            if (res == null) return

            if (resultCode != Activity.RESULT_OK || data == null) {
                res.success(null)
                return
            }
            val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            val best = matches?.firstOrNull()?.trim()
            res.success(if (best.isNullOrEmpty()) null else best)
            return
        }
        if (requestCode == REQ_PICK_IMAGE) {
            val res = pendingImageResult
            pendingImageResult = null
            if (res == null) return

            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                res.success(null)
                return
            }

            try {
                val outFile = File(filesDir, "profile_avatar_${System.currentTimeMillis()}.jpg")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                        output.flush()
                    }
                }
                if (outFile.exists() && outFile.length() > 0) {
                    res.success(outFile.absolutePath)
                } else {
                    res.success(null)
                }
            } catch (e: Exception) {
                res.success(null)
            }
        }
    }
}
