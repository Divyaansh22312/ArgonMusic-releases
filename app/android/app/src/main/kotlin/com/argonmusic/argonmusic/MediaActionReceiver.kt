package com.argonmusic.argonmusic

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * High-priority BroadcastReceiver for notification and lock screen playback action buttons.
 * Guarantees zero-latency execution exempt from Android 12+ Notification Trampoline Restrictions.
 */
class MediaActionReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "MediaActionReceiver"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        Log.i(TAG, "MediaActionReceiver onReceive: action=$action")

        val service = ArgonMediaService.activeInstance
        if (service != null) {
            service.mainHandler.post {
                when (action) {
                    ArgonMediaService.ACTION_TOGGLE_PLAY_PAUSE -> service.handleTogglePlayPause()
                    ArgonMediaService.ACTION_PLAY -> service.handlePlay()
                    ArgonMediaService.ACTION_PAUSE -> service.handlePause()
                    ArgonMediaService.ACTION_NEXT -> service.handleNext()
                    ArgonMediaService.ACTION_PREV -> service.handlePrevious()
                    ArgonMediaService.ACTION_STOP -> service.handleStop()
                }
            }
        } else {
            val startIntent = Intent(context, ArgonMediaService::class.java).apply {
                this.action = action
            }
            ArgonMediaService.safeStart(context, startIntent)
        }
    }
}
