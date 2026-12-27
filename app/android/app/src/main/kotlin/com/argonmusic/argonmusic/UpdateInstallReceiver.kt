package com.argonmusic.argonmusic

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

/**
 * Receives commit status callbacks from Android's PackageInstaller.Session
 * for in-app APK updates (no browser, no external file manager).
 */
class UpdateInstallReceiver : BroadcastReceiver() {
    companion object {
        var onStatusUpdate: ((status: String, message: String?) -> Unit)? = null
    }

    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -999)
        val statusMsg = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)

        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirmIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirmIntent != null) {
                    confirmIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    try {
                        context.startActivity(confirmIntent)
                        onStatusUpdate?.invoke("pending_user_confirmation", null)
                    } catch (e: Exception) {
                        onStatusUpdate?.invoke("failed", "Unable to launch system install dialog: ${e.message}")
                    }
                } else {
                    onStatusUpdate?.invoke("failed", "Missing system confirmation intent.")
                }
            }
            PackageInstaller.STATUS_SUCCESS -> {
                onStatusUpdate?.invoke("success", "Update installed successfully.")
            }
            PackageInstaller.STATUS_FAILURE_ABORTED -> {
                onStatusUpdate?.invoke("aborted", "Installation was cancelled.")
            }
            PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> {
                onStatusUpdate?.invoke(
                    "incompatible_signature",
                    "This update is signed with a different key or incompatible with the installed app.",
                )
            }
            PackageInstaller.STATUS_FAILURE_STORAGE -> {
                onStatusUpdate?.invoke("failed", "Not enough storage space to install update.")
            }
            else -> {
                onStatusUpdate?.invoke(
                    "failed",
                    statusMsg ?: "Android PackageInstaller failed (status $status).",
                )
            }
        }
    }
}
