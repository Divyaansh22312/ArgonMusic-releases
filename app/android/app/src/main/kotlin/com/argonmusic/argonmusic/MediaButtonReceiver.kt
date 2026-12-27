package com.argonmusic.argonmusic

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import android.view.KeyEvent

/**
 * BroadcastReceiver for handling media button key events sent by the system,
 * Bluetooth headsets, wired earphone buttons, and car stereos.
 */
class MediaButtonReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "ArgonMediaButton"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (Intent.ACTION_MEDIA_BUTTON != intent.action) {
            return
        }

        @Suppress("DEPRECATION")
        val keyEvent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
        }

        // Ignore key-up and key-repeat events to prevent double-toggles
        if (keyEvent != null && (keyEvent.action != KeyEvent.ACTION_DOWN || keyEvent.repeatCount > 0)) {
            return
        }

        Log.i(TAG, "MediaButtonReceiver received: action=${intent.action}, keyEvent=$keyEvent")

        // If service is already running, dispatch directly on its handler to avoid foreground-service race conditions
        val active = ArgonMediaService.activeInstance
        if (active != null && keyEvent != null) {
            val handled = when (keyEvent.keyCode) {
                KeyEvent.KEYCODE_HEADSETHOOK -> {
                    active.mainHandler.post { active.handleHeadsetHookFromReceiver() }
                    true
                }
                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> {
                    active.mainHandler.post { active.handleTogglePlayPause() }
                    true
                }
                KeyEvent.KEYCODE_MEDIA_PLAY -> {
                    active.mainHandler.post { active.handlePlay() }
                    true
                }
                KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                    active.mainHandler.post { if (active.isPlaying) active.handlePause() else active.handlePlay() }
                    true
                }
                KeyEvent.KEYCODE_MEDIA_NEXT -> {
                    active.mainHandler.post { active.handleNext() }
                    true
                }
                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                    active.mainHandler.post { active.handlePrevious() }
                    true
                }
                KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> {
                    active.mainHandler.post { active.handleFastForward() }
                    true
                }
                KeyEvent.KEYCODE_MEDIA_REWIND -> {
                    active.mainHandler.post { active.handleRewind() }
                    true
                }
                else -> false
            }
            if (handled) return
        }

        // Forward to the running ArgonMediaService
        val serviceIntent = Intent(context, ArgonMediaService::class.java).apply {
            action = Intent.ACTION_MEDIA_BUTTON
            if (keyEvent != null) {
                putExtra(Intent.EXTRA_KEY_EVENT, keyEvent)
            }
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to start ArgonMediaService from MediaButtonReceiver: ${e.message}")
        }
    }
}
