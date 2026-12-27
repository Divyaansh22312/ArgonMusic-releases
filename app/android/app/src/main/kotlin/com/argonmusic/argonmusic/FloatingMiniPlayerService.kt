package com.argonmusic.argonmusic

import android.content.Context

/**
 * Play-Protect-safe compatibility stub.
 *
 * SYSTEM_ALERT_WINDOW / TYPE_APPLICATION_OVERLAY was removed in v3.9.39 so Android
 * devices never flag ArgonMusic as a dangerous overlay app. Floating mini-player
 * functionality now uses native Android Picture-in-Picture (PiP), Home Screen
 * Widgets, and Rich Media Notifications which require zero sensitive permissions.
 */
object FloatingMiniPlayerService {
    @Volatile
    var isRunning: Boolean = false
        private set

    fun canDrawOverlays(context: Context): Boolean = false

    fun startOrUpdate(
        context: Context,
        title: String,
        artist: String,
        lyricLine: String,
        isPlaying: Boolean,
    ) {
        isRunning = false
    }

    fun stopOverlay(context: Context) {
        isRunning = false
    }
}
