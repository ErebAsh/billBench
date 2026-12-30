// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

package io.github.erebash.billbench

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Native Android Storage Access Framework (`ACTION_OPEN_DOCUMENT`) bridge for
 * selecting photos and local backup/CSV files without storage permissions.
 * Exposes `billbench/file_picker`.
 */
class FilePickerBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "billbench/file_picker")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private var pendingResult: MethodChannel.Result? = null
    private var pendingRequestCode: Int = 0

    init {
        channel.setMethodCallHandler(::onMethodCall)
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickImage" -> launchDocumentPicker(
                requestCode = REQUEST_PICK_IMAGE,
                mimeType = "image/*",
                result = result,
            )
            "pickFile" -> {
                val mimeType = call.argument<String>("mimeType")
                    ?.takeIf { it.isNotBlank() }
                    ?: "*/*"
                launchDocumentPicker(
                    requestCode = REQUEST_PICK_FILE,
                    mimeType = mimeType,
                    result = result,
                )
            }
            else -> result.notImplemented()
        }
    }

    private fun launchDocumentPicker(
        requestCode: Int,
        mimeType: String,
        result: MethodChannel.Result,
    ) {
        if (pendingResult != null) {
            result.error("picker_busy", "A file picker dialog is already active.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
        }
        pendingResult = result
        pendingRequestCode = requestCode
        try {
            activity.startActivityForResult(intent, requestCode)
        } catch (exc: Exception) {
            pendingResult = null
            pendingRequestCode = 0
            result.error(
                "picker_launch_failed",
                exc.localizedMessage ?: "Unable to open Android file picker.",
                null,
            )
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_IMAGE && requestCode != REQUEST_PICK_FILE) {
            return false
        }
        val result = pendingResult ?: return true
        pendingResult = null
        pendingRequestCode = 0

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result.success(null)
            return true
        }

        val uri = data.data!!
        ioExecutor.execute {
            try {
                if (requestCode == REQUEST_PICK_IMAGE) {
                    val bytes = readUriBytesLimited(uri, MAX_IMAGE_BYTES)
                    mainHandler.post { result.success(bytes) }
                } else {
                    val copied = copyUriToTempFile(uri, MAX_FILE_BYTES)
                    mainHandler.post { result.success(copied) }
                }
            } catch (exc: Exception) {
                mainHandler.post {
                    result.error(
                        "file_read_failed",
                        exc.localizedMessage ?: "Unable to read selected file.",
                        null,
                    )
                }
            }
        }
        return true
    }

    private fun readUriBytesLimited(uri: Uri, maxBytes: Long): ByteArray {
        val resolver = activity.contentResolver
        resolver.openInputStream(uri)?.use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(16 * 1024)
            var total = 0L
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) break
                total += read
                if (total > maxBytes) {
                    throw IllegalStateException("Selected image exceeds ${maxBytes / (1024 * 1024)} MB limit.")
                }
                out.write(buffer, 0, read)
            }
            val bytes = out.toByteArray()
            if (bytes.isEmpty()) {
                throw IllegalStateException("Selected file is empty.")
            }
            return bytes
        } ?: throw IllegalStateException("Cannot open selected image.")
    }

    private fun copyUriToTempFile(uri: Uri, maxBytes: Long): Map<String, String> {
        val resolver = activity.contentResolver
        val displayName = resolveDisplayName(uri) ?: "selected_file"
        val safeName = displayName.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val outFile = File(
            activity.cacheDir,
            "billbench_picked_${System.currentTimeMillis()}_$safeName",
        )
        var total = 0L
        resolver.openInputStream(uri)?.use { input ->
            FileOutputStream(outFile).use { output ->
                val buffer = ByteArray(16 * 1024)
                while (true) {
                    val read = input.read(buffer)
                    if (read <= 0) break
                    total += read
                    if (total > maxBytes) {
                        outFile.delete()
                        throw IllegalStateException("Selected file exceeds ${maxBytes / (1024 * 1024)} MB limit.")
                    }
                    output.write(buffer, 0, read)
                }
            }
        } ?: throw IllegalStateException("Cannot open selected file.")

        if (total == 0L) {
            outFile.delete()
            throw IllegalStateException("Selected file is empty.")
        }
        return mapOf(
            "path" to outFile.absolutePath,
            "name" to displayName,
        )
    }

    private fun resolveDisplayName(uri: Uri): String? {
        activity.contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) {
                    return cursor.getString(idx)
                }
            }
        }
        return uri.lastPathSegment
    }

    fun dispose() {
        pendingResult = null
        channel.setMethodCallHandler(null)
        ioExecutor.shutdownNow()
    }

    companion object {
        private const val REQUEST_PICK_IMAGE = 9401
        private const val REQUEST_PICK_FILE = 9402
        private const val MAX_IMAGE_BYTES = 25L * 1024L * 1024L
        private const val MAX_FILE_BYTES = 128L * 1024L * 1024L
    }
}
