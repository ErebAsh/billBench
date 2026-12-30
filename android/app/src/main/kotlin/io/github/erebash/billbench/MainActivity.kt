package io.github.erebash.billbench

import android.content.Intent
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.github.erebash.billbench.audio.AudioPcmBridge
import io.github.erebash.billbench.audio.SpeechIntentBridge
import io.github.erebash.billbench.hardware.ScaleBridge

class MainActivity : FlutterActivity() {
    private var scaleBridge: ScaleBridge? = null
    private var filePickerBridge: FilePickerBridge? = null
    private var audioPcmBridge: AudioPcmBridge? = null
    private var speechIntentBridge: SpeechIntentBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { splashScreenView ->
                splashScreenView.remove()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        scaleBridge?.dispose()
        scaleBridge = ScaleBridge(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
        filePickerBridge?.dispose()
        filePickerBridge = FilePickerBridge(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
        audioPcmBridge?.dispose()
        audioPcmBridge = AudioPcmBridge(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
        speechIntentBridge?.dispose()
        speechIntentBridge = SpeechIntentBridge(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun onPause() {
        audioPcmBridge?.onHostPause()
        super.onPause()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (filePickerBridge?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (speechIntentBridge?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (scaleBridge?.onRequestPermissionsResult(requestCode, permissions, grantResults) == true) {
            return
        }
        if (audioPcmBridge?.onRequestPermissionsResult(requestCode, permissions, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        speechIntentBridge?.dispose()
        speechIntentBridge = null
        audioPcmBridge?.dispose()
        audioPcmBridge = null
        filePickerBridge?.dispose()
        filePickerBridge = null
        scaleBridge?.dispose()
        scaleBridge = null
        super.onDestroy()
    }
}
