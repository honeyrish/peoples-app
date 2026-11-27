package com.peoplesapp.peoples_app

import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

// FlutterFragmentActivity is required by local_auth (biometric prompt).
class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // App lock: hide the app's content in the Recent apps view and block
        // screenshots while the lock is enabled.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peoples_app/privacy")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Backup encryption: PBKDF2-HMAC-SHA256 key derivation. Android's
        // built-in implementation is far faster than pure Dart, and it runs on
        // a worker thread so the UI keeps moving.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peoples_app/crypto")
            .setMethodCallHandler { call, result ->
                if (call.method != "pbkdf2") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val password = call.argument<String>("password")!!
                val salt = call.argument<ByteArray>("salt")!!
                val iterations = call.argument<Int>("iterations")!!
                worker.execute {
                    try {
                        val spec = PBEKeySpec(password.toCharArray(), salt, iterations, 256)
                        val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                            .generateSecret(spec).encoded
                        spec.clearPassword()
                        main.post { result.success(key) }
                    } catch (e: Exception) {
                        main.post { result.error("PBKDF2_FAILED", e.javaClass.simpleName, null) }
                    }
                }
            }
    }
}
