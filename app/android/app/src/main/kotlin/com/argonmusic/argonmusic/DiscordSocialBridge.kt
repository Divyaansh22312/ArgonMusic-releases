package com.argonmusic.argonmusic

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log

/**
 * Official Android Discord Social SDK Rich Presence bridge.
 * Supports:
 * 1. Direct local RPC via the installed official Discord Android app (zero sign-in).
 * 2. Official Discord Social SDK OAuth2 PKCE linking (openid + sdk.social_layer_presence)
 *    as a resilient fallback when local Discord RPC service is unavailable or background-killed.
 */
object DiscordSocialBridge {
    private const val TAG = "ArgonDiscordSocial"
    private const val DISCORD_PACKAGE = "com.discord"
    private const val DISCORD_RPC_ACTION = "com.discord.socialsdk.rpc.IDiscordRpcService"
    private const val PREFS_OAUTH = "argon_discord_oauth"
    private const val KEY_APP_ID = "app_id"
    private const val KEY_ACCESS_TOKEN = "access_token"
    private const val KEY_REFRESH_TOKEN = "refresh_token"
    private const val KEY_EXPIRES_AT_MS = "expires_at_ms"

    @Volatile
    private var nativeLoaded = false

    @Volatile
    private var activityInitialized = false

    @Volatile
    private var appContext: Context? = null

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var pendingAuthCallback: ((Boolean, String) -> Unit)? = null

    init {
        try {
            System.loadLibrary("discord_partner_sdk")
        } catch (e: Throwable) {
            Log.w(TAG, "discord_partner_sdk preload note: ${e.message}")
        }
        try {
            System.loadLibrary("argon_discord_social")
            nativeLoaded = true
        } catch (e: Throwable) {
            Log.e(TAG, "Failed to load argon_discord_social: ${e.message}")
            nativeLoaded = false
        }
    }

    private external fun nativeInit(appId: Long): Boolean
    private external fun nativeConnectWithTokens(
        appId: Long,
        accessToken: String,
        refreshToken: String,
        needsRefresh: Boolean,
    ): Boolean
    private external fun nativeAuthorize(appId: Long): Boolean
    private external fun nativeUnlinkOAuth(appId: Long, accessToken: String)
    private external fun nativeUpdateRichPresence(
        appId: Long,
        name: String,
        type: Int,
        statusDisplayType: Int,
        details: String,
        state: String,
        largeImage: String,
        largeText: String,
        smallImage: String,
        smallText: String,
        startSec: Long,
        endSec: Long,
        buttonLabel: String,
        buttonUrl: String,
    ): Boolean

    private external fun nativeClearRichPresence()
    private external fun nativeGetStatus(): String
    private external fun nativeShutdown()

    @JvmStatic
    fun onNativeTokensUpdated(accessToken: String, refreshToken: String, expiresInSec: Long) {
        val ctx = appContext ?: return
        try {
            val prefs = ctx.getSharedPreferences(PREFS_OAUTH, Context.MODE_PRIVATE)
            if (accessToken.isBlank() && refreshToken.isBlank()) {
                prefs.edit()
                    .remove(KEY_ACCESS_TOKEN)
                    .remove(KEY_REFRESH_TOKEN)
                    .remove(KEY_EXPIRES_AT_MS)
                    .apply()
            } else {
                val expiresAtMs = if (expiresInSec > 0) {
                    System.currentTimeMillis() + (expiresInSec * 1000L)
                } else {
                    0L
                }
                prefs.edit()
                    .putString(KEY_ACCESS_TOKEN, accessToken)
                    .putString(KEY_REFRESH_TOKEN, refreshToken)
                    .putLong(KEY_EXPIRES_AT_MS, expiresAtMs)
                    .apply()
            }
        } catch (e: Throwable) {
            Log.w(TAG, "Failed persisting OAuth tokens: ${e.message}")
        }
    }

    @JvmStatic
    fun onNativeAuthCompleted(success: Boolean, message: String) {
        val cb = pendingAuthCallback
        pendingAuthCallback = null
        if (cb != null) {
            mainHandler.post {
                try {
                    cb(success, message)
                } catch (e: Throwable) {
                    Log.w(TAG, "Auth callback note: ${e.message}")
                }
            }
        }
    }

    fun initActivity(activity: Activity) {
        appContext = activity.applicationContext
        if (activity.isFinishing || activity.isDestroyed) return
        try {
            val clazz = Class.forName("com.discord.socialsdk.DiscordSocialSdkInit")
            val method = clazz.getMethod("setEngineActivity", Activity::class.java)
            method.invoke(null, activity)
            activityInitialized = true
            Log.i(TAG, "DiscordSocialSdkInit.setEngineActivity registered")
        } catch (e: Throwable) {
            Log.w(TAG, "DiscordSocialSdkInit reflection note: ${e.message}")
        }
    }

    fun isDiscordInstalled(context: Context): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    DISCORD_PACKAGE,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(DISCORD_PACKAGE, 0)
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun hasDiscordRpcService(context: Context): Boolean {
        return try {
            val intent = Intent(DISCORD_RPC_ACTION).setPackage(DISCORD_PACKAGE)
            val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.resolveService(
                    intent,
                    PackageManager.ResolveInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.resolveService(intent, 0)
            }
            resolved != null
        } catch (_: Throwable) {
            false
        }
    }

    fun isOAuthLinked(context: Context): Boolean {
        return try {
            val prefs = context.getSharedPreferences(PREFS_OAUTH, Context.MODE_PRIVATE)
            val access = prefs.getString(KEY_ACCESS_TOKEN, "") ?: ""
            val refresh = prefs.getString(KEY_REFRESH_TOKEN, "") ?: ""
            access.isNotBlank() || refresh.isNotBlank()
        } catch (_: Throwable) {
            false
        }
    }

    fun connect(context: Context, appIdStr: String): Boolean {
        appContext = context.applicationContext
        if (!nativeLoaded) return false
        val appId = appIdStr.trim().toLongOrNull() ?: return false
        return try {
            val prefs = context.getSharedPreferences(PREFS_OAUTH, Context.MODE_PRIVATE)
            val savedAppId = prefs.getString(KEY_APP_ID, "") ?: ""
            val access = prefs.getString(KEY_ACCESS_TOKEN, "") ?: ""
            val refresh = prefs.getString(KEY_REFRESH_TOKEN, "") ?: ""
            val expiresAtMs = prefs.getLong(KEY_EXPIRES_AT_MS, 0L)
            if (savedAppId == appIdStr.trim() && (access.isNotBlank() || refresh.isNotBlank())) {
                val nowMs = System.currentTimeMillis()
                // Refresh proactively if within 24 hours of expiration
                val needsRefresh = access.isBlank() || (expiresAtMs > 0L && nowMs + 86_400_000L >= expiresAtMs)
                nativeConnectWithTokens(appId, access, refresh, needsRefresh)
            } else {
                nativeInit(appId)
            }
        } catch (e: Throwable) {
            Log.e(TAG, "connect error: ${e.message}")
            false
        }
    }

    fun authorize(context: Context, appIdStr: String, callback: (Boolean, String) -> Unit) {
        appContext = context.applicationContext
        if (!nativeLoaded) {
            callback(false, "SDK_UNAVAILABLE")
            return
        }
        val appId = appIdStr.trim().toLongOrNull()
        if (appId == null) {
            callback(false, "MISSING_APP_ID")
            return
        }
        try {
            val prefs = context.getSharedPreferences(PREFS_OAUTH, Context.MODE_PRIVATE)
            prefs.edit().putString(KEY_APP_ID, appIdStr.trim()).apply()
            pendingAuthCallback?.invoke(false, "Replaced by new request")
            pendingAuthCallback = callback
            val started = nativeAuthorize(appId)
            if (!started) {
                pendingAuthCallback = null
                callback(false, "Could not start Discord authorization")
            }
        } catch (e: Throwable) {
            pendingAuthCallback = null
            callback(false, e.message ?: "Authorization failed")
        }
    }

    fun unlinkAccount(context: Context, appIdStr: String) {
        appContext = context.applicationContext
        val prefs = context.getSharedPreferences(PREFS_OAUTH, Context.MODE_PRIVATE)
        val access = prefs.getString(KEY_ACCESS_TOKEN, "") ?: ""
        prefs.edit().clear().apply()
        if (!nativeLoaded) return
        val appId = appIdStr.trim().toLongOrNull() ?: 0L
        try {
            nativeUnlinkOAuth(appId, access)
        } catch (e: Throwable) {
            Log.w(TAG, "nativeUnlinkOAuth error: ${e.message}")
        }
    }

    fun updateActivity(
        context: Context,
        appIdStr: String,
        name: String,
        type: Int,
        statusDisplayType: Int,
        details: String,
        state: String,
        largeImage: String,
        largeText: String,
        smallImage: String,
        smallText: String,
        startSec: Long,
        endSec: Long,
        buttonLabel: String,
        buttonUrl: String,
    ): Boolean {
        appContext = context.applicationContext
        if (!nativeLoaded) return false
        val appId = appIdStr.trim().toLongOrNull() ?: return false
        return try {
            connect(context, appIdStr)
            nativeUpdateRichPresence(
                appId = appId,
                name = name,
                type = type,
                statusDisplayType = statusDisplayType,
                details = details,
                state = state,
                largeImage = largeImage,
                largeText = largeText,
                smallImage = smallImage,
                smallText = smallText,
                startSec = startSec,
                endSec = endSec,
                buttonLabel = buttonLabel,
                buttonUrl = buttonUrl,
            )
        } catch (e: Throwable) {
            Log.e(TAG, "nativeUpdateRichPresence error: ${e.message}")
            false
        }
    }

    fun clearActivity() {
        if (!nativeLoaded) return
        try {
            nativeClearRichPresence()
        } catch (e: Throwable) {
            Log.w(TAG, "nativeClearRichPresence error: ${e.message}")
        }
    }

    fun getStatus(context: Context): String {
        appContext = context.applicationContext
        if (!nativeLoaded) return "SDK_UNAVAILABLE"
        val raw = try {
            nativeGetStatus()
        } catch (e: Throwable) {
            return "ERROR: ${e.message}"
        }
        if (isOAuthLinked(context)) {
            return raw
        }
        if (!isDiscordInstalled(context)) {
            return "DISCORD_NOT_INSTALLED"
        }
        if ((raw == "READY" || raw == "DISCONNECTED") && !hasDiscordRpcService(context)) {
            return "RPC_SERVICE_UNAVAILABLE"
        }
        return raw
    }

    fun shutdown() {
        pendingAuthCallback = null
        if (!nativeLoaded) return
        try {
            nativeShutdown()
        } catch (e: Throwable) {
            Log.w(TAG, "nativeShutdown error: ${e.message}")
        }
    }
}
