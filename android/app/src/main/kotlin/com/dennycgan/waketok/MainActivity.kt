package com.dennycgan.waketok

import android.content.Intent
import com.dennycgan.waketok.host.HostBindings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var hostBindings: HostBindings? = null

    override fun popSystemNavigator(): Boolean {
        moveTaskToBack(true)
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        hostBindings?.unregister(flutterEngine.dartExecutor.binaryMessenger)
        hostBindings = HostBindings.register(this, flutterEngine.dartExecutor.binaryMessenger, flutterEngine.renderer)
    }

    override fun onStart() {
        super.onStart()
        hostBindings?.playbackLifecycle(true)
    }

    override fun onResume() {
        super.onResume()
        hostBindings?.onResume()
    }

    override fun onStop() {
        hostBindings?.playbackLifecycle(false)
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        hostBindings?.unregister(flutterEngine.dartExecutor.binaryMessenger)
        hostBindings = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val handled = hostBindings?.onActivityResult(requestCode, resultCode) == true
        if (!handled) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        val handled = hostBindings?.onRequestPermissionsResult(requestCode, grantResults) == true
        if (!handled) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }
}
