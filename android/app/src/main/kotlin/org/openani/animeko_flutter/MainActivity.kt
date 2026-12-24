package org.openani.animeko_flutter

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "animeko/android_multicast",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> {
                    acquireMulticastLock()
                    result.success(null)
                }
                "release" -> {
                    releaseMulticastLock()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun acquireMulticastLock() {
        try {
            val lock = multicastLock ?: run {
                val wifiManager =
                    applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                        ?: return
                wifiManager.createMulticastLock("animeko_dlna_ssdp").apply {
                    setReferenceCounted(false)
                    multicastLock = this
                }
            }
            if (!lock.isHeld) {
                lock.acquire()
            }
        } catch (_: Throwable) {
            // Best-effort on restricted ROMs or emulators without Wi-Fi service.
        }
    }

    private fun releaseMulticastLock() {
        try {
            val lock = multicastLock ?: return
            if (lock.isHeld) {
                lock.release()
            }
        } catch (_: Throwable) {
            // Ignore release errors.
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        releaseMulticastLock()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        releaseMulticastLock()
        super.onDestroy()
    }
}
