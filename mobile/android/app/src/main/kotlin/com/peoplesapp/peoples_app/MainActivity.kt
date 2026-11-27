package com.peoplesapp.peoples_app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.CallLog
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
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
    private var pendingCallPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // App lock: hide the app's content in the Recent apps view and block
        // screenshots while the lock is enabled.
        MethodChannel(messenger, "peoples_app/privacy").setMethodCallHandler { call, result ->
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
        MethodChannel(messenger, "peoples_app/crypto").setMethodCallHandler { call, result ->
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

        // Call history (read-only, READ_CALL_LOG only): lets the app notice
        // calls with people you track. Numbers never leave the phone.
        MethodChannel(messenger, "peoples_app/calls").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(hasCallLogPermission())
                "requestPermission" -> {
                    if (hasCallLogPermission()) {
                        result.success(true)
                    } else {
                        pendingCallPermission?.success(false)
                        pendingCallPermission = result
                        ActivityCompat.requestPermissions(
                            this, arrayOf(Manifest.permission.READ_CALL_LOG), CALL_LOG_REQUEST)
                    }
                }
                "recentCalls" -> {
                    if (!hasCallLogPermission()) {
                        result.error("NO_PERMISSION", null, null)
                        return@setMethodCallHandler
                    }
                    val since = (call.argument<Number>("sinceMs") ?: 0).toLong()
                    worker.execute {
                        try {
                            val calls = readCalls(since)
                            main.post { result.success(calls) }
                        } catch (e: Exception) {
                            main.post { result.error("READ_FAILED", e.javaClass.simpleName, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasCallLogPermission() = ContextCompat.checkSelfPermission(
        this, Manifest.permission.READ_CALL_LOG) == PackageManager.PERMISSION_GRANTED

    private fun readCalls(sinceMs: Long): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        contentResolver.query(
            CallLog.Calls.CONTENT_URI,
            arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.DATE, CallLog.Calls.DURATION, CallLog.Calls.TYPE),
            "${CallLog.Calls.DATE} >= ?",
            arrayOf(sinceMs.toString()),
            "${CallLog.Calls.DATE} DESC",
        )?.use { c ->
            while (c.moveToNext() && out.size < 500) {
                out.add(mapOf(
                    "number" to c.getString(0),
                    "date" to c.getLong(1),
                    "duration" to c.getLong(2),
                    "type" to c.getInt(3),
                ))
            }
        }
        return out
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CALL_LOG_REQUEST) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingCallPermission?.success(granted)
            pendingCallPermission = null
        }
    }

    companion object {
        private const val CALL_LOG_REQUEST = 4711
    }
}
