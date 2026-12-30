// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

package io.github.erebash.billbench.audio

import android.app.Activity
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Native Android `RecognizerIntent.ACTION_RECOGNIZE_SPEECH` foreground dialog bridge.
 *
 * Used as a resilient fallback when headless `SpeechRecognizer` is blocked by
 * OEM/MIUI background restrictions or fails on a device.
 * Exposes `billbench/speech_intent`.
 */
class SpeechIntentBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private var pendingResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(::onMethodCall)
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isIntentAvailable" -> {
                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                val resolved = intent.resolveActivity(activity.packageManager) != null
                result.success(resolved)
            }
            "recognizeSpeech" -> {
                if (pendingResult != null) {
                    result.error(
                        "speech_busy",
                        "Voice prompt is already open.",
                        null,
                    )
                    return
                }
                val rawLocale = call.argument<String>("localeId")?.trim().orEmpty()
                val localeTag = rawLocale.replace('_', '-').ifEmpty { "hi-IN" }
                val prompt = call.argument<String>("prompt")
                    ?.takeIf { it.isNotBlank() }
                    ?: "Speak items (e.g. 20 rupaye ki cheeni)"

                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(
                        RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                        RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                    )
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, localeTag)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, localeTag)
                    putExtra(RecognizerIntent.EXTRA_PROMPT, prompt)
                    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                }

                if (intent.resolveActivity(activity.packageManager) == null) {
                    result.error(
                        "speech_intent_unavailable",
                        "No Android voice input dialog is installed on this phone.",
                        null,
                    )
                    return
                }

                pendingResult = result
                try {
                    activity.startActivityForResult(intent, REQUEST_SPEECH_INTENT)
                } catch (exc: Exception) {
                    pendingResult = null
                    result.error(
                        "speech_intent_failed",
                        exc.localizedMessage ?: "Unable to start Android voice input.",
                        null,
                    )
                }
            }
            else -> result.notImplemented()
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_SPEECH_INTENT) {
            return false
        }
        val result = pendingResult ?: return true
        pendingResult = null

        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null)
            return true
        }
        val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
        val topTranscript = matches?.firstOrNull()?.trim().orEmpty()
        result.success(if (topTranscript.isEmpty()) null else topTranscript)
        return true
    }

    fun dispose() {
        pendingResult = null
        channel.setMethodCallHandler(null)
    }

    companion object {
        private const val CHANNEL_NAME = "billbench/speech_intent"
        private const val REQUEST_SPEECH_INTENT = 9412
    }
}
