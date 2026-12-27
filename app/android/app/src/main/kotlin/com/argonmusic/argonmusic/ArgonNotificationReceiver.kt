package com.argonmusic.argonmusic

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import kotlin.random.Random

/**
 * OS-scheduled BroadcastReceiver delivering ArgonMusic's playful randomized notifications
 * every 2 to 12 hours without keeping any background service alive.
 */
class ArgonNotificationReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "ArgonFunNotify"
        private const val CHANNEL_ID = "argon_fun_reminders"
        private const val NOTIF_ID = 4041
        private const val REQUEST_CODE = 4042
        const val ACTION_FUN_REMINDER = "com.argonmusic.argonmusic.FUN_REMINDER"

        private val MESSAGES = listOf(
            "🎵 Your vibe is calling. Open ArgonMusic!",
            "👀 Still listening to silence?",
            "🎧 Ready for your next lossless session? Jump back in!",
            "✨ A Forgotten Gem in your library is waiting for a spin.",
            "🔥 Your ears deserve something fresh — tap to explore!",
            "🎯 Up for a quick round of Guess The Track?",
            "🌙 Late-night playlist energy unlocked. Come listen!"
        )

        fun scheduleNext(context: Context, enabled: Boolean, immediateDelayMs: Long? = null) {
            val prefs = context.getSharedPreferences("ArgonNotifications", Context.MODE_PRIVATE)
            prefs.edit().putBoolean("enabled", enabled).apply()

            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = Intent(context, ArgonNotificationReceiver::class.java).apply {
                action = ACTION_FUN_REMINDER
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pi = PendingIntent.getBroadcast(context, REQUEST_CODE, intent, flags)

            if (!enabled) {
                alarmManager.cancel(pi)
                Log.i(TAG, "Fun notifications cancelled")
                return
            }

            // Randomized interval between 2 hours (7,200,000 ms) and 12 hours (43,200,000 ms)
            val delayMs = immediateDelayMs ?: run {
                val hoursChoices = listOf(2, 3, 4, 6, 8, 10, 12)
                val baseHours = hoursChoices[Random.nextInt(hoursChoices.size)]
                val jitterMin = Random.nextInt(-15, 16)
                val totalMin = (baseHours * 60 + jitterMin).coerceIn(120, 720)
                totalMin * 60_000L
            }

            val triggerAt = SystemClock.elapsedRealtime() + delayMs
            alarmManager.set(AlarmManager.ELAPSED_REALTIME, triggerAt, pi)
            Log.i(TAG, "Scheduled next fun notification in ${delayMs / 60000} min")
        }

        fun showNotificationNow(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "ArgonMusic Vibes & Reminders",
                    NotificationManager.IMPORTANCE_DEFAULT
                ).apply {
                    description = "Playful reminders and musical vibe prompts"
                }
                nm.createNotificationChannel(ch)
            }

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            launchIntent.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val contentIntent = PendingIntent.getActivity(context, 4043, launchIntent, flags)

            val msg = MESSAGES[Random.nextInt(MESSAGES.size)]
            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("ArgonMusic")
                .setContentText(msg)
                .setAutoCancel(true)
                .setContentIntent(contentIntent)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .build()

            try {
                nm.notify(NOTIF_ID, notification)
            } catch (e: SecurityException) {
                Log.w(TAG, "POST_NOTIFICATIONS permission not granted: ${e.message}")
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val prefs = context.getSharedPreferences("ArgonNotifications", Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean("enabled", true)
        if (!enabled) return

        // Avoid interrupting if music is actively playing right now
        val activePlaying = ArgonMediaService.activeInstance?.isPlaying == true
        if (!activePlaying) {
            showNotificationNow(context)
        }
        // Schedule subsequent randomized reminder (2h..12h)
        scheduleNext(context, true)
    }
}
