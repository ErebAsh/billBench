// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

package io.github.erebash.billbench.audio

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Arrays
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.max

/**
 * Native Android `AudioRecord` volatile-RAM PCM streamer for offline VAD & STT (`Phase 151`).
 *
 * Guarantees per `SECURITY.md §3.2`:
 * - `0` `.wav` or `.pcm` files written to storage; all buffers remain strictly in volatile RAM.
 * - Native `short[]` and `float[]` buffers are explicitly overwritten with zeros on stop, pause,
 *   error, or activity backgrounding (`onHostPause`).
 * - Exposes `billbench/audio_pcm` (`MethodChannel`) and `billbench/audio_pcm_stream` (`EventChannel`).
 */
class AudioPcmBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private val capturing = AtomicBoolean(false)
    private val captureLock = Any()

    private var audioRecord: AudioRecord? = null
    private var captureThread: Thread? = null

    @Volatile
    private var currentSampleRate: Int = DEFAULT_SAMPLE_RATE

    @Volatile
    private var currentFrameSamples: Int = DEFAULT_FRAME_SAMPLES

    @Volatile
    private var currentMinBufferBytes: Int = 0

    @Volatile
    private var currentAudioSourceLabel: String = "none"

    @Volatile
    private var lastErrorMessage: String? = null

    private val framesEmitted = AtomicLong(0L)
    private val samplesEmitted = AtomicLong(0L)
    private val overrunCount = AtomicLong(0L)

    private enum class PendingPermPurpose {
        NONE,
        CHECK_ONLY,
        START_CAPTURE,
    }

    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingPermPurpose: PendingPermPurpose = PendingPermPurpose.NONE
    private var pendingPermRequestedAtMs: Long = 0L
    private var pendingStartSampleRate: Int = DEFAULT_SAMPLE_RATE
    private var pendingStartFrameSamples: Int = DEFAULT_FRAME_SAMPLES

    init {
        methodChannel.setMethodCallHandler { call, result -> handleMethodCall(call, result) }
        eventChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                eventSink = events
            }

            override fun onCancel(arguments: Any?) {
                eventSink = null
            }
        })
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startCapture" -> handleStartCapture(call, result)
            "stopCapture" -> {
                stopCaptureInternal()
                result.success(null)
            }
            "checkPermission" -> result.success(evaluatePermissionState())
            "requestPermission" -> handleRequestPermission(result)
            "getAudioStatus" -> result.success(buildStatusMap())
            "openAppSettings" -> result.success(openAppSettingsScreen())
            else -> result.notImplemented()
        }
    }

    private fun handleStartCapture(call: MethodCall, result: MethodChannel.Result) {
        val sampleRate = call.argument<Int>("sampleRate") ?: DEFAULT_SAMPLE_RATE
        val frameSamples = call.argument<Int>("frameSamples") ?: DEFAULT_FRAME_SAMPLES
        Log.i(TAG, "handleStartCapture rate=$sampleRate frame=$frameSamples")
        if (!SUPPORTED_SAMPLE_RATES.contains(sampleRate)) {
            result.error(
                "hardware_unavailable",
                "Unsupported PCM sample rate: $sampleRate Hz.",
                null,
            )
            return
        }
        if (frameSamples < MIN_FRAME_SAMPLES || frameSamples > MAX_FRAME_SAMPLES) {
            result.error(
                "hardware_unavailable",
                "Unsupported PCM frame size: $frameSamples samples.",
                null,
            )
            return
        }

        if (!hasRecordAudioPermission()) {
            expireStalePendingPermission()
            if (pendingPermResult != null) {
                result.error("audio_busy", "Microphone permission prompt already active.", null)
                return
            }
            pendingPermResult = result
            pendingPermPurpose = PendingPermPurpose.START_CAPTURE
            pendingPermRequestedAtMs = System.currentTimeMillis()
            pendingStartSampleRate = sampleRate
            pendingStartFrameSamples = frameSamples
            Log.i(TAG, "Requesting RECORD_AUDIO permission for startCapture")
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.RECORD_AUDIO),
                REQUEST_RECORD_AUDIO,
            )
            return
        }

        startCaptureAfterPermission(sampleRate, frameSamples, result)
    }

    private fun handleRequestPermission(result: MethodChannel.Result) {
        if (hasRecordAudioPermission()) {
            Log.i(TAG, "handleRequestPermission: already granted")
            result.success(PERM_GRANTED)
            return
        }
        expireStalePendingPermission()
        if (pendingPermResult != null) {
            result.error("audio_busy", "Permission prompt already in progress.", null)
            return
        }
        pendingPermResult = result
        pendingPermPurpose = PendingPermPurpose.CHECK_ONLY
        pendingPermRequestedAtMs = System.currentTimeMillis()
        Log.i(TAG, "handleRequestPermission: calling ActivityCompat.requestPermissions")
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            REQUEST_RECORD_AUDIO,
        )
    }

    private fun expireStalePendingPermission() {
        val stale = pendingPermResult ?: return
        val ageMs = System.currentTimeMillis() - pendingPermRequestedAtMs
        if (ageMs < 15_000L) return
        pendingPermResult = null
        pendingPermPurpose = PendingPermPurpose.NONE
        pendingPermRequestedAtMs = 0L
        runCatching { stale.success(evaluatePermissionState()) }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_RECORD_AUDIO) return false
        val elapsedMs = System.currentTimeMillis() - pendingPermRequestedAtMs
        val pending = pendingPermResult ?: return true
        val purpose = pendingPermPurpose
        val targetRate = pendingStartSampleRate
        val targetFrameSamples = pendingStartFrameSamples
        pendingPermResult = null
        pendingPermPurpose = PendingPermPurpose.NONE
        pendingPermRequestedAtMs = 0L

        val granted = hasRecordAudioPermission() ||
            (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
        Log.i(TAG, "onRequestPermissionsResult granted=$granted elapsedMs=$elapsedMs purpose=$purpose")
        if (!granted) {
            val wasDeniedBefore = wasPermissionDeniedBefore()
            markPermissionDenied()
            val showRationale = ActivityCompat.shouldShowRequestPermissionRationale(
                activity,
                Manifest.permission.RECORD_AUDIO,
            )
            val isPermanent = !showRationale && (wasDeniedBefore || elapsedMs < 350L)
            val state = if (isPermanent) PERM_PERMANENTLY_DENIED else PERM_DENIED
            if (purpose == PendingPermPurpose.START_CAPTURE) {
                lastErrorMessage = if (isPermanent) {
                    "Microphone permission is disabled in Android Settings."
                } else {
                    "Microphone permission denied."
                }
                val code = if (isPermanent) "permanently_denied" else "permission_denied"
                pending.error(
                    code,
                    if (isPermanent) {
                        "Microphone permission is disabled in Android Settings. Open Settings to allow microphone access."
                    } else {
                        "Microphone permission is required for voice billing."
                    },
                    null,
                )
            } else {
                pending.success(state)
            }
            return true
        }

        clearPermissionDeniedMarker()
        if (purpose == PendingPermPurpose.START_CAPTURE) {
            startCaptureAfterPermission(targetRate, targetFrameSamples, pending)
        } else {
            pending.success(PERM_GRANTED)
        }
        return true
    }

    @SuppressLint("MissingPermission")
    private fun startCaptureAfterPermission(
        sampleRate: Int,
        frameSamples: Int,
        result: MethodChannel.Result,
    ) {
        synchronized(captureLock) {
            if (capturing.get()) {
                result.error(
                    "audio_busy",
                    "Microphone capture is already running.",
                    null,
                )
                return
            }

            val minBufBytes = AudioRecord.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            if (minBufBytes == AudioRecord.ERROR_BAD_VALUE || minBufBytes <= 0) {
                lastErrorMessage = "Audio hardware rejected $sampleRate Hz mono PCM."
                result.error(
                    "hardware_unavailable",
                    lastErrorMessage,
                    null,
                )
                return
            }

            val frameBytes = frameSamples * 2
            val bufferBytes = max(minBufBytes * 2, frameBytes * 8)

            val created = createAudioRecordWithFallback(sampleRate, bufferBytes)
            if (created == null) {
                lastErrorMessage = "Unable to initialize Android AudioRecord."
                result.error(
                    "hardware_unavailable",
                    lastErrorMessage,
                    null,
                )
                return
            }

            val (recorder, sourceLabel) = created
            try {
                recorder.startRecording()
                if (recorder.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                    recorder.release()
                    lastErrorMessage = "Microphone is busy in another app."
                    result.error("audio_busy", lastErrorMessage, null)
                    return
                }
            } catch (exc: Exception) {
                runCatching { recorder.release() }
                lastErrorMessage = exc.localizedMessage ?: "Failed to start AudioRecord."
                result.error("audio_busy", lastErrorMessage, null)
                return
            }

            audioRecord = recorder
            currentSampleRate = sampleRate
            currentFrameSamples = frameSamples
            currentMinBufferBytes = bufferBytes
            currentAudioSourceLabel = sourceLabel
            lastErrorMessage = null
            framesEmitted.set(0L)
            samplesEmitted.set(0L)
            overrunCount.set(0L)
            capturing.set(true)

            val thread = Thread(
                { runCaptureLoop(recorder, frameSamples) },
                "billbench-audio-pcm",
            ).apply {
                isDaemon = true
            }
            captureThread = thread
            thread.start()
            result.success(true)
        }
    }

    @SuppressLint("MissingPermission")
    private fun createAudioRecordWithFallback(
        sampleRate: Int,
        bufferBytes: Int,
    ): Pair<AudioRecord, String>? {
        val candidates = listOf(
            MediaRecorder.AudioSource.VOICE_RECOGNITION to "voice_recognition",
            MediaRecorder.AudioSource.MIC to "mic",
            MediaRecorder.AudioSource.DEFAULT to "default",
        )
        for ((source, label) in candidates) {
            val candidate = try {
                AudioRecord(
                    source,
                    sampleRate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    bufferBytes,
                )
            } catch (_: Exception) {
                null
            }
            if (candidate != null) {
                if (candidate.state == AudioRecord.STATE_INITIALIZED) {
                    return candidate to label
                }
                runCatching { candidate.release() }
            }
        }
        return null
    }

    private fun runCaptureLoop(recorder: AudioRecord, frameSamples: Int) {
        val shortBuf = ShortArray(frameSamples)
        try {
            while (capturing.get()) {
                val readCount = recorder.read(shortBuf, 0, frameSamples)
                if (readCount == AudioRecord.ERROR_DEAD_OBJECT ||
                    readCount == AudioRecord.ERROR_INVALID_OPERATION
                ) {
                    overrunCount.incrementAndGet()
                    lastErrorMessage = "Audio hardware disconnected during capture."
                    mainHandler.post {
                        eventSink?.error(
                            "hardware_unavailable",
                            lastErrorMessage,
                            null,
                        )
                    }
                    break
                }
                if (readCount <= 0) {
                    if (readCount < 0) {
                        overrunCount.incrementAndGet()
                    }
                    continue
                }
                if (readCount < frameSamples) {
                    overrunCount.incrementAndGet()
                }

                // Convert strictly in volatile RAM to symmetric float32 in [-1.0, 1.0].
                val floatChunk = FloatArray(readCount)
                for (i in 0 until readCount) {
                    val norm = shortBuf[i].toFloat() / 32768.0f
                    floatChunk[i] = norm.coerceIn(-1.0f, 1.0f)
                    shortBuf[i] = 0
                }
                framesEmitted.incrementAndGet()
                samplesEmitted.addAndGet(readCount.toLong())

                mainHandler.post {
                    val sink = eventSink
                    if (sink != null && capturing.get()) {
                        sink.success(floatChunk)
                    }
                    // Scrub float chunk immediately after platform codec copy.
                    Arrays.fill(floatChunk, 0.0f)
                }
            }
        } catch (exc: Exception) {
            if (capturing.get()) {
                lastErrorMessage = exc.localizedMessage ?: "Audio capture loop error."
                mainHandler.post {
                    eventSink?.error("hardware_unavailable", lastErrorMessage, null)
                }
            }
        } finally {
            Arrays.fill(shortBuf, 0)
            capturing.set(false)
        }
    }

    private fun stopCaptureInternal() {
        if (pendingPermPurpose == PendingPermPurpose.START_CAPTURE) {
            val pending = pendingPermResult
            pendingPermResult = null
            pendingPermPurpose = PendingPermPurpose.NONE
            pendingPermRequestedAtMs = 0L
            pending?.error(
                "capture_cancelled",
                "Microphone capture was cancelled.",
                null,
            )
        }
        val threadToJoin: Thread?
        synchronized(captureLock) {
            capturing.set(false)
            val rec = audioRecord
            audioRecord = null
            threadToJoin = captureThread
            captureThread = null
            if (rec != null) {
                runCatching { rec.stop() }
                runCatching { rec.release() }
            }
        }
        if (threadToJoin != null && threadToJoin !== Thread.currentThread()) {
            runCatching { threadToJoin.join(350L) }
        }
    }

    /**
     * Immediately halts live microphone capture when the app enters background
     * or screen locks (`SECURITY.md §3.2`).
     */
    fun onHostPause() {
        if (capturing.get()) {
            stopCaptureInternal()
        }
    }

    private fun hasRecordAudioPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun evaluatePermissionState(): String {
        // Never block requestPermission() from checkPermission() using a stale
        // flag; always let requestPermission() invoke the OS prompt first.
        return if (hasRecordAudioPermission()) PERM_GRANTED else PERM_DENIED
    }

    private fun wasPermissionDeniedBefore(): Boolean {
        return activity
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_RECORD_AUDIO_REQUESTED, false)
    }

    private fun markPermissionDenied() {
        activity
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_RECORD_AUDIO_REQUESTED, true)
            .apply()
    }

    private fun clearPermissionDeniedMarker() {
        activity
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_RECORD_AUDIO_REQUESTED)
            .apply()
    }

    private fun openAppSettingsScreen(): Boolean {
        return try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", activity.packageName, null),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun buildStatusMap(): Map<String, Any?> {
        return mapOf(
            "capturing" to capturing.get(),
            "sampleRate" to currentSampleRate,
            "frameSamples" to currentFrameSamples,
            "minBufferBytes" to currentMinBufferBytes,
            "audioSource" to currentAudioSourceLabel,
            "framesEmitted" to framesEmitted.get(),
            "samplesEmitted" to samplesEmitted.get(),
            "overrunCount" to overrunCount.get(),
            "lastError" to lastErrorMessage,
        )
    }

    fun dispose() {
        pendingPermResult = null
        pendingPermPurpose = PendingPermPurpose.NONE
        stopCaptureInternal()
        eventSink = null
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    companion object {
        private const val TAG = "BillBenchAudioPcm"
        private const val METHOD_CHANNEL = "billbench/audio_pcm"
        private const val EVENT_CHANNEL = "billbench/audio_pcm_stream"
        private const val REQUEST_RECORD_AUDIO = 9410
        private const val PREFS_NAME = "billbench_audio_prefs"
        private const val KEY_RECORD_AUDIO_REQUESTED = "record_audio_requested"

        private const val DEFAULT_SAMPLE_RATE = 16000
        private const val DEFAULT_FRAME_SAMPLES = 320
        private const val MIN_FRAME_SAMPLES = 80
        private const val MAX_FRAME_SAMPLES = 4096
        private val SUPPORTED_SAMPLE_RATES = setOf(8000, 16000, 44100, 48000)

        private const val PERM_GRANTED = "granted"
        private const val PERM_DENIED = "denied"
        private const val PERM_PERMANENTLY_DENIED = "permanentlyDenied"
    }
}
