package com.peoplesapp.peoples_app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.os.Build
import android.provider.CallLog
import android.telephony.TelephonyManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/// After a phone call with someone in the app ends, asks "Anything to
/// remember?" with a one-tap voice note. Opt-in (Settings > After-call notes).
/// The number is matched on the phone against the app's own database; nothing
/// is uploaded.
class CallEndReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(ENABLED, false)) return
        when (intent.getStringExtra(TelephonyManager.EXTRA_STATE)) {
            TelephonyManager.EXTRA_STATE_OFFHOOK ->
                if (prefs.getLong(CALL_STARTED, 0L) == 0L) {
                    prefs.edit().putLong(CALL_STARTED, System.currentTimeMillis()).apply()
                }
            TelephonyManager.EXTRA_STATE_IDLE -> {
                val started = prefs.getLong(CALL_STARTED, 0L)
                if (started == 0L) return // a missed or rejected call, or already handled
                prefs.edit().remove(CALL_STARTED).apply()
                val pending = goAsync()
                Thread {
                    try {
                        // The call log is written a moment after the call ends.
                        Thread.sleep(2500)
                        onCallEnded(context.applicationContext, started)
                    } catch (e: Exception) {
                        // Never crash the phone app's broadcast.
                    } finally {
                        pending.finish()
                    }
                }.start()
            }
        }
    }

    private fun onCallEnded(context: Context, startedMs: Long) {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALL_LOG) !=
            PackageManager.PERMISSION_GRANTED) return
        var number: String? = null
        var duration = 0L
        context.contentResolver.query(
            CallLog.Calls.CONTENT_URI,
            arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.DURATION),
            "${CallLog.Calls.DATE} >= ?",
            arrayOf((startedMs - 120_000).toString()),
            "${CallLog.Calls.DATE} DESC",
        )?.use { c ->
            if (c.moveToFirst()) {
                number = c.getString(0)
                duration = c.getLong(1)
            }
        }
        if (duration < MIN_SECONDS) return
        val key = phoneKey(number) ?: return
        val person = findPerson(context, key) ?: return
        notify(context, person.first, person.second)
    }

    /// (id, name) of the person with this number, from the app's database.
    private fun findPerson(context: Context, key: String): Pair<Long, String>? {
        val file = context.getDatabasePath("peoples_app.db")
        if (!file.exists()) return null
        val db = SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY)
        try {
            db.rawQuery("SELECT id, name, phone FROM person WHERE phone IS NOT NULL", null).use { c ->
                while (c.moveToNext()) {
                    if (phoneKey(c.getString(2)) == key) return Pair(c.getLong(0), c.getString(1))
                }
            }
        } finally {
            db.close()
        }
        return null
    }

    private fun notify(context: Context, personId: Long, name: String) {
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL, "After-call notes", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "A quick prompt to note what you talked about after a call"
            })
        }
        val first = name.trim().split(Regex("\\s+")).first()
        fun open(voice: Boolean, code: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                putExtra(MainActivity.EXTRA_ACTION, "after_call")
                putExtra(MainActivity.EXTRA_PERSON, personId)
                putExtra(MainActivity.EXTRA_VOICE, voice)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            return PendingIntent.getActivity(context, code, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
        val id = NOTIFICATION_BASE + personId.toInt()
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_notify)
            .setContentTitle("Call with $first")
            .setContentText("Anything to remember? Tap to record a quick voice note.")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setAutoCancel(true)
            .setTimeoutAfter(6 * 60 * 60 * 1000L)
            .setContentIntent(open(true, id))
            .addAction(0, "Voice note", open(true, id + 1))
            .addAction(0, "Type a note", open(false, id + 2))
            .build()
        NotificationManagerCompat.from(context).notify(id, notification)
    }

    companion object {
        const val PREFS = "after_call"
        const val ENABLED = "enabled"
        private const val CALL_STARTED = "call_started"
        private const val CHANNEL = "after_call"
        private const val MIN_SECONDS = 20L
        private const val NOTIFICATION_BASE = 4_000_000

        /// Last 10 digits, so "+91 98765-43210" and "098765 43210" match.
        fun phoneKey(number: String?): String? {
            val digits = number?.filter { it.isDigit() } ?: return null
            if (digits.length < 7) return null
            return if (digits.length > 10) digits.takeLast(10) else digits
        }
    }
}
