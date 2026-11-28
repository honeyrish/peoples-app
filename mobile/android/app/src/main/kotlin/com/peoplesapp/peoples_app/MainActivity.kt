package com.peoplesapp.peoples_app

import android.Manifest
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import android.provider.CallLog
import android.provider.OpenableColumns
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.zip.ZipInputStream
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

// FlutterFragmentActivity is required by local_auth (biometric prompt).
class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /// Permission requests waiting for an answer, by request code.
    private val pendingPermissions = mutableMapOf<Int, MethodChannel.Result>()
    private var intents: MethodChannel? = null
    private var initialConsumed = false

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
                "hasPermission" -> result.success(has(Manifest.permission.READ_CALL_LOG))
                "requestPermission" ->
                    request(arrayOf(Manifest.permission.READ_CALL_LOG), CALL_LOG_REQUEST, result)
                "recentCalls" -> {
                    if (!has(Manifest.permission.READ_CALL_LOG)) {
                        result.error("NO_PERMISSION", null, null)
                        return@setMethodCallHandler
                    }
                    val since = (call.argument<Number>("sinceMs") ?: 0).toLong()
                    background(result) { readCalls(since) }
                }
                else -> result.notImplemented()
            }
        }

        // Calendar (read-only): meetings with people you track get a brief.
        MethodChannel(messenger, "peoples_app/calendar").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(has(Manifest.permission.READ_CALENDAR))
                "requestPermission" ->
                    request(arrayOf(Manifest.permission.READ_CALENDAR), CALENDAR_REQUEST, result)
                "events" -> {
                    if (!has(Manifest.permission.READ_CALENDAR)) {
                        result.error("NO_PERMISSION", null, null)
                        return@setMethodCallHandler
                    }
                    val from = (call.argument<Number>("fromMs") ?: 0).toLong()
                    val to = (call.argument<Number>("toMs") ?: 0).toLong()
                    background(result) { readEvents(from, to) }
                }
                else -> result.notImplemented()
            }
        }

        // After-call notes: a notification after calls with people you track
        // (see CallEndReceiver). Needs the phone-state and call-log permissions.
        MethodChannel(messenger, "peoples_app/after_call").setMethodCallHandler { call, result ->
            val prefs = getSharedPreferences(CallEndReceiver.PREFS, MODE_PRIVATE)
            when (call.method) {
                "enabled" -> result.success(
                    prefs.getBoolean(CallEndReceiver.ENABLED, false) &&
                        has(Manifest.permission.READ_PHONE_STATE) &&
                        has(Manifest.permission.READ_CALL_LOG))
                "setEnabled" -> {
                    if (call.arguments != true) {
                        prefs.edit().putBoolean(CallEndReceiver.ENABLED, false).apply()
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    val wrapped = object : MethodChannel.Result {
                        override fun success(granted: Any?) {
                            if (granted == true) {
                                prefs.edit().putBoolean(CallEndReceiver.ENABLED, true).apply()
                            }
                            result.success(granted == true)
                        }
                        override fun error(c: String, m: String?, d: Any?) = result.error(c, m, d)
                        override fun notImplemented() = result.notImplemented()
                    }
                    request(
                        arrayOf(Manifest.permission.READ_PHONE_STATE, Manifest.permission.READ_CALL_LOG),
                        AFTER_CALL_REQUEST, wrapped)
                }
                else -> result.notImplemented()
            }
        }

        // Things that open the app: text or chats shared from other apps, the
        // after-call notification and the "Quick note" tile.
        intents = MethodChannel(messenger, "peoples_app/intents").also { ch ->
            ch.setMethodCallHandler { call, result ->
                if (call.method != "initial") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (initialConsumed) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                initialConsumed = true
                val launch = intent
                background(result) { describe(launch) }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        worker.execute {
            val data = try { describe(intent) } catch (e: Exception) { null }
            if (data != null) main.post { intents?.invokeMethod("intent", data) }
        }
    }

    /// What [intent] asks the app to do, or null for a normal launch.
    private fun describe(intent: Intent?): Map<String, Any?>? {
        if (intent == null) return null
        when (intent.getStringExtra(EXTRA_ACTION)) {
            "after_call" -> return mapOf(
                "type" to "after_call",
                "personId" to intent.getLongExtra(EXTRA_PERSON, 0L),
                "voice" to intent.getBooleanExtra(EXTRA_VOICE, true))
            "quick_note" -> return mapOf("type" to "quick_note")
        }
        if (intent.action == Intent.ACTION_SEND) {
            val stream = streamOf(intent)
            if (stream != null) return readShared(listOf(stream))
            val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return null
            return mapOf(
                "type" to "share_text",
                "text" to text.take(MAX_TEXT),
                "subject" to intent.getStringExtra(Intent.EXTRA_SUBJECT))
        }
        if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            @Suppress("DEPRECATION")
            val uris = intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: return null
            return readShared(uris)
        }
        return null
    }

    @Suppress("DEPRECATION")
    private fun streamOf(intent: Intent): Uri? = intent.getParcelableExtra(Intent.EXTRA_STREAM)

    /// The first text file among [uris] (or inside a .zip), e.g. an exported
    /// WhatsApp chat.
    private fun readShared(uris: List<Uri>): Map<String, Any?>? {
        for (uri in uris) {
            val name = displayName(uri) ?: uri.lastPathSegment ?: ""
            val lower = name.lowercase()
            val text = when {
                lower.endsWith(".zip") -> readZipText(uri)
                lower.endsWith(".txt") || typeOf(uri)?.startsWith("text/") == true ->
                    readText(uri)
                else -> null
            } ?: continue
            return mapOf("type" to "share_file", "text" to text, "name" to name)
        }
        return mapOf("type" to "share_unsupported")
    }

    private fun typeOf(uri: Uri): String? = try { contentResolver.getType(uri) } catch (e: Exception) { null }

    private fun displayName(uri: Uri): String? = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
    } catch (e: Exception) { null }

    private fun readText(uri: Uri): String? = try {
        contentResolver.openInputStream(uri)?.use { input ->
            val bytes = input.readBytes()
            String(bytes, Charsets.UTF_8).takeLast(MAX_TEXT)
        }
    } catch (e: Exception) { null }

    private fun readZipText(uri: Uri): String? = try {
        contentResolver.openInputStream(uri)?.use { input ->
            ZipInputStream(input).use { zip ->
                var entry = zip.nextEntry
                var found: String? = null
                while (entry != null && found == null) {
                    if (!entry.isDirectory && entry.name.lowercase().endsWith(".txt")) {
                        found = String(zip.readBytes(), Charsets.UTF_8).takeLast(MAX_TEXT)
                    }
                    entry = zip.nextEntry
                }
                found
            }
        }
    } catch (e: Exception) { null }

    private fun has(permission: String) =
        ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED

    private fun request(permissions: Array<String>, code: Int, result: MethodChannel.Result) {
        if (permissions.all { has(it) }) {
            result.success(true)
            return
        }
        pendingPermissions.remove(code)?.success(false)
        pendingPermissions[code] = result
        ActivityCompat.requestPermissions(this, permissions, code)
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("FAILED", e.javaClass.simpleName, null) }
            }
        }
    }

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

    private fun readEvents(fromMs: Long, toMs: Long): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, fromMs)
            ContentUris.appendId(it, toMs)
        }.build()
        contentResolver.query(
            uri,
            arrayOf(
                CalendarContract.Instances.EVENT_ID,
                CalendarContract.Instances.TITLE,
                CalendarContract.Instances.BEGIN,
                CalendarContract.Instances.ALL_DAY,
            ),
            null, null,
            "${CalendarContract.Instances.BEGIN} ASC",
        )?.use { c ->
            while (c.moveToNext() && out.size < 200) {
                val eventId = c.getLong(0)
                out.add(mapOf(
                    "title" to (c.getString(1) ?: ""),
                    "begin" to c.getLong(2),
                    "allDay" to (c.getInt(3) == 1),
                    "attendees" to readAttendees(eventId),
                ))
            }
        }
        return out
    }

    private fun readAttendees(eventId: Long): List<Map<String, String>> {
        val out = mutableListOf<Map<String, String>>()
        contentResolver.query(
            CalendarContract.Attendees.CONTENT_URI,
            arrayOf(CalendarContract.Attendees.ATTENDEE_NAME, CalendarContract.Attendees.ATTENDEE_EMAIL),
            "${CalendarContract.Attendees.EVENT_ID} = ?",
            arrayOf(eventId.toString()),
            null,
        )?.use { c ->
            while (c.moveToNext() && out.size < 50) {
                out.add(mapOf("name" to (c.getString(0) ?: ""), "email" to (c.getString(1) ?: "")))
            }
        }
        return out
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val pending = pendingPermissions.remove(requestCode) ?: return
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        pending.success(granted)
    }

    companion object {
        private const val CALL_LOG_REQUEST = 4711
        private const val CALENDAR_REQUEST = 4712
        private const val AFTER_CALL_REQUEST = 4713
        private const val MAX_TEXT = 400_000

        const val EXTRA_ACTION = "peoples_app_action"
        const val EXTRA_PERSON = "peoples_app_person"
        const val EXTRA_VOICE = "peoples_app_voice"
    }
}
