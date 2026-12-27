package com.argonmusic.argonmusic

import android.app.Activity
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.PowerManager
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Log
import android.view.KeyEvent
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import android.Manifest
import android.app.UiModeManager
import android.content.ClipData
import android.content.pm.ActivityInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.content.res.Configuration
import java.security.MessageDigest
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.MediaRecorder
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.opengl.GLUtils
import android.os.Handler
import android.os.Looper
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.view.Surface
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.sin
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.FileWriter
import java.io.PrintWriter
import java.io.StringWriter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : FlutterActivity() {
    companion object {
        private const val TAG = "ArgonMainActivity"
        const val DOWNLOAD_CHANNEL_ID = "argon_downloads_channel"
        const val DOWNLOAD_CHANNEL_NAME = "ArgonMusic Downloads"

        init {
            try {
                System.loadLibrary("c++_shared")
            } catch (e: Throwable) {
                Log.w(TAG, "c++_shared load: ${e.message}")
            }
            try {
                System.loadLibrary("rust_core")
            } catch (e: Throwable) {
                Log.e(TAG, "Failed to load rust_core native library: ${e.message}")
            }
        }
    }

    private var fileOpenChannel: MethodChannel? = null
    private var pendingOpenFile: Map<String, String>? = null
    private var pendingDeepLink: String? = null
    private var pendingVoiceSearchResult: MethodChannel.Result? = null
    private var pendingSystemSearchQuery: String? = null
    private var pipMiniPlayerEnabled: Boolean = false
    private var lastPlaybackIsPlaying: Boolean = false

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipMiniPlayerEnabled && lastPlaybackIsPlaying && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                if (packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) {
                    val params = android.app.PictureInPictureParams.Builder()
                        .setAspectRatio(android.util.Rational(16, 9))
                        .build()
                    enterPictureInPictureMode(params)
                }
            } catch (e: Throwable) {
                Log.w(TAG, "PiP auto-enter skipped: ${e.message}")
            }
        }
    }

    private external fun initAndroidContext(context: Context)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        volumeControlStream = AudioManager.STREAM_MUSIC
        setupAndroidCrashHandler()
        checkAndLogPreviousAnr()
        try {
            initAndroidContext(applicationContext)
        } catch (e: Throwable) {
            Log.e(TAG, "initAndroidContext error: ${e.message}")
        }
        DiscordSocialBridge.initActivity(this)
        disableDefaultFocusHighlights()
        requestMaxDisplayRefreshRate()
        handleIncomingIntent(intent)
    }

    private fun requestMaxDisplayRefreshRate() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val activeDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    display
                } else {
                    @Suppress("DEPRECATION")
                    windowManager.defaultDisplay
                } ?: return
                val currentMode = activeDisplay.mode
                val bestMode = activeDisplay.supportedModes
                    .filter {
                        it.physicalWidth == currentMode.physicalWidth &&
                            it.physicalHeight == currentMode.physicalHeight
                    }
                    .maxByOrNull { it.refreshRate }
                if (bestMode != null && bestMode.refreshRate > currentMode.refreshRate) {
                    val attrs = window.attributes
                    attrs.preferredDisplayModeId = bestMode.modeId
                    window.attributes = attrs
                    Log.i(TAG, "Requested high refresh rate mode: ${bestMode.refreshRate}Hz")
                }
            }
        } catch (e: Throwable) {
            Log.w(TAG, "requestMaxDisplayRefreshRate skipped: ${e.message}")
        }
    }

    private fun disableDefaultFocusHighlights() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        fun clearTree(v: android.view.View?) {
            if (v == null) return
            v.defaultFocusHighlightEnabled = false
            if (v is android.view.ViewGroup) {
                for (i in 0 until v.childCount) {
                    clearTree(v.getChildAt(i))
                }
            }
        }
        window?.decorView?.post { clearTree(window?.decorView) }
    }

    override fun onResume() {
        super.onResume()
        DiscordSocialBridge.initActivity(this)
        disableDefaultFocusHighlights()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.action == Intent.ACTION_SEARCH || intent.action == "com.google.android.gms.actions.SEARCH_ACTION") {
            val q = intent.getStringExtra(android.app.SearchManager.QUERY)?.trim()
            if (!q.isNullOrEmpty()) {
                pendingSystemSearchQuery = q
            }
        }
        if (intent.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!sharedText.isNullOrEmpty()) {
                val urlMatch = Regex("""(?:https?|argonremote|argonmusic)://[^\s<>"]+""").find(sharedText)?.value
                if (!urlMatch.isNullOrEmpty()) {
                    dispatchDeepLink(urlMatch)
                }
            }
            return
        }
        if (intent.action == Intent.ACTION_VIEW) {
            val uri = intent.data
            if (uri != null) {
                val scheme = uri.scheme?.lowercase(Locale.ROOT)
                if (scheme == "http" || scheme == "https" || scheme == "argonremote" || scheme == "argonmusic") {
                    dispatchDeepLink(uri.toString())
                    return
                }
                Thread {
                    val resolved = resolveUriToFile(applicationContext, uri)
                    if (resolved != null) {
                        runOnUiThread {
                            val channel = fileOpenChannel
                            if (channel != null) {
                                channel.invokeMethod("onFileOpen", resolved)
                            } else {
                                pendingOpenFile = resolved
                            }
                        }
                    }
                }.start()
            }
        }
    }

    private fun dispatchDeepLink(url: String) {
        runOnUiThread {
            val channel = fileOpenChannel
            if (channel != null) {
                channel.invokeMethod("onDeepLink", url)
            } else {
                pendingDeepLink = url
            }
        }
    }

    private fun resolveUriToFile(context: Context, uri: Uri?): Map<String, String>? {
        if (uri == null) return null

        if (uri.scheme == "file") {
            val rawPath = uri.path ?: return null
            val decodedPath = try { Uri.decode(rawPath) } catch (_: Exception) { rawPath }
            val file = File(decodedPath)
            if (file.exists()) {
                return mapOf("path" to file.absolutePath, "name" to file.name)
            }
            val rawFile = File(rawPath)
            if (rawFile.exists()) {
                return mapOf("path" to rawFile.absolutePath, "name" to rawFile.name)
            }
        }

        if (uri.scheme == "content") {
            var displayName = "Opened Audio"
            try {
                context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIndex != -1 && cursor.moveToFirst()) {
                        val name = cursor.getString(nameIndex)
                        if (!name.isNullOrEmpty()) {
                            displayName = name
                        }
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "Failed querying OpenableColumns.DISPLAY_NAME: ${e.message}")
            }

            // Attempt direct MediaStore filepath resolution
            try {
                val projection = arrayOf(MediaStore.Audio.Media.DATA)
                context.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                    val dataIndex = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)
                    if (dataIndex != -1 && cursor.moveToFirst()) {
                        val realPath = cursor.getString(dataIndex)
                        if (!realPath.isNullOrEmpty()) {
                            val realFile = File(realPath)
                            if (realFile.exists() && realFile.canRead()) {
                                return mapOf("path" to realFile.absolutePath, "name" to displayName)
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "Direct MediaStore query note: ${e.message}")
            }

            // Stream to cache directory for reliable playback by Symphonia native engine
            try {
                val cacheDir = File(context.cacheDir, "opened_audio").apply { mkdirs() }
                val now = System.currentTimeMillis()
                // Clean older cached opened audio files (> 24 hours)
                cacheDir.listFiles()?.forEach { f ->
                    if (now - f.lastModified() > 86400000L) {
                        try { f.delete() } catch (_: Exception) {}
                    }
                }

                val baseNameOnly = File(displayName).name
                val safeName = baseNameOnly.replace(Regex("[^a-zA-Z0-9._-]"), "_").ifBlank { "opened_audio" }
                var ext = ""
                val lastDot = safeName.lastIndexOf('.')
                if (lastDot == -1 || lastDot < safeName.length - 5) {
                    val mime = try { context.contentResolver.getType(uri) } catch (_: Exception) { null }
                    ext = when (mime) {
                        "audio/flac", "application/flac", "application/x-flac" -> ".flac"
                        "audio/mpeg", "audio/mp3" -> ".mp3"
                        "audio/ogg", "audio/ogg", "application/ogg", "application/x-ogg" -> ".ogg"
                        "audio/x-wav", "audio/wav" -> ".wav"
                        "audio/mp4", "audio/m4a", "audio/x-m4a" -> ".m4a"
                        "audio/aac" -> ".aac"
                        "audio/opus" -> ".opus"
                        else -> ""
                    }
                }
                val targetFile = File(cacheDir, "${System.currentTimeMillis()}_$safeName$ext")
                if (!targetFile.canonicalPath.startsWith(cacheDir.canonicalPath + File.separator)) {
                    return null
                }
                context.contentResolver.openInputStream(uri)?.use { input ->
                    targetFile.outputStream().use { output ->
                        input.copyTo(output)
                    }
                }
                if (targetFile.exists() && targetFile.length() > 0) {
                    return mapOf("path" to targetFile.absolutePath, "name" to displayName)
                }
            } catch (e: Exception) {
                Log.e(TAG, "Failed caching content URI: ${e.message}", e)
            }
        }
        return null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val discordChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.player/discord_rpc")
        discordChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "connect" -> {
                    val clientId = call.argument<String>("clientId") ?: ""
                    result.success(DiscordSocialBridge.connect(applicationContext, clientId))
                }
                "updateActivity" -> {
                    val ok = DiscordSocialBridge.updateActivity(
                        context = applicationContext,
                        appIdStr = call.argument<String>("clientId") ?: "",
                        name = call.argument<String>("name") ?: "ArgonMusic",
                        type = (call.argument<Number>("type"))?.toInt() ?: 2,
                        statusDisplayType = (call.argument<Number>("statusDisplayType"))?.toInt() ?: 0,
                        details = call.argument<String>("details") ?: "",
                        state = call.argument<String>("state") ?: "",
                        largeImage = call.argument<String>("largeImage") ?: "",
                        largeText = call.argument<String>("largeText") ?: "",
                        smallImage = call.argument<String>("smallImage") ?: "",
                        smallText = call.argument<String>("smallText") ?: "",
                        startSec = (call.argument<Number>("startSec"))?.toLong() ?: 0L,
                        endSec = (call.argument<Number>("endSec"))?.toLong() ?: 0L,
                        buttonLabel = call.argument<String>("buttonLabel") ?: "",
                        buttonUrl = call.argument<String>("buttonUrl") ?: "",
                    )
                    result.success(ok)
                }
                "authorize" -> {
                    val clientId = call.argument<String>("clientId") ?: ""
                    DiscordSocialBridge.initActivity(this)
                    DiscordSocialBridge.authorize(applicationContext, clientId) { ok, msg ->
                        result.success(mapOf("ok" to ok, "message" to msg))
                    }
                }
                "unlinkAccount" -> {
                    val clientId = call.argument<String>("clientId") ?: ""
                    DiscordSocialBridge.unlinkAccount(applicationContext, clientId)
                    result.success(true)
                }
                "isLinked" -> {
                    result.success(DiscordSocialBridge.isOAuthLinked(applicationContext))
                }
                "clearActivity" -> {
                    DiscordSocialBridge.clearActivity()
                    result.success(true)
                }
                "disconnect" -> {
                    DiscordSocialBridge.shutdown()
                    result.success(true)
                }
                "getStatus" -> {
                    result.success(DiscordSocialBridge.getStatus(applicationContext))
                }
                else -> result.notImplemented()
            }
        }

        val mediaChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.player/media_session")
        mediaChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    val intent = Intent(applicationContext, ArgonMediaService::class.java).apply {
                        action = ArgonMediaService.ACTION_START
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        applicationContext.startForegroundService(intent)
                    } else {
                        applicationContext.startService(intent)
                    }
                    result.success(true)
                }
                "updateMetadata" -> {
                    val title = call.argument<String>("title") ?: ""
                    val artist = call.argument<String>("artist") ?: ""
                    val album = call.argument<String>("album") ?: ""
                    val durationMs = (call.argument<Number>("durationMs"))?.toLong() ?: 0L
                    val coverUrl = call.argument<String>("coverUrl")
                    ArgonMediaService.updateMetadata(applicationContext, title, artist, album, durationMs, coverUrl)
                    result.success(true)
                }
                "updatePlaybackState" -> {
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    val positionMs = (call.argument<Number>("positionMs"))?.toLong() ?: 0L
                    val durationMs = (call.argument<Number>("durationMs"))?.toLong()
                    lastPlaybackIsPlaying = isPlaying
                    ArgonMediaService.updatePlayback(applicationContext, isPlaying, positionMs, durationMs)
                    result.success(true)
                }
                "updateThemeColors" -> {
                    val accentColor = (call.argument<Number>("accentColor"))?.toInt()
                    val surfaceColor = (call.argument<Number>("surfaceColor"))?.toInt()
                    ArgonMediaService.updateThemeColors(accentColor, surfaceColor)
                    result.success(true)
                }
                "updateLiveLyrics" -> {
                    val prevLine = call.argument<String>("prevLine") ?: ""
                    val currentLine = call.argument<String>("currentLine") ?: ""
                    val nextLine = call.argument<String>("nextLine") ?: ""
                    val isSynced = call.argument<Boolean>("isSynced") ?: false
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    val title = call.argument<String>("title") ?: ""
                    val artist = call.argument<String>("artist") ?: ""
                    ArgonWidgetProvider.updateLiveLyrics(
                        context = applicationContext,
                        prevLine = prevLine,
                        currentLine = currentLine,
                        nextLine = nextLine,
                        isSynced = isSynced,
                        isPlaying = isPlaying,
                        title = title,
                        artist = artist,
                    )
                    result.success(true)
                }
                "setFloatingMiniPlayer" -> {
                    // Play-Protect-safe Picture-in-Picture mini-player (no dangerous SYSTEM_ALERT_WINDOW overlay)
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    pipMiniPlayerEnabled = enabled
                    if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
                    ) {
                        result.success(true)
                    } else {
                        result.success(!enabled)
                    }
                }
                "stopService" -> {
                    pipMiniPlayerEnabled = false
                    ArgonMediaService.stopService(applicationContext)
                    result.success(true)
                }
                "requestIgnoreBatteryOptimizations" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        val isIgnoring = pm?.isIgnoringBatteryOptimizations(packageName) ?: false
                        if (!isIgnoring) {
                            try {
                                val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                            } catch (e: Exception) {
                                try {
                                    val appSettingsIntent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                        data = Uri.parse("package:$packageName")
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(appSettingsIntent)
                                } catch (e2: Exception) {
                                    Log.w(TAG, "Failed opening battery settings: ${e2.message}")
                                }
                            }
                        }
                        result.success(isIgnoring)
                    } else {
                        result.success(true)
                    }
                }
                "isIgnoringBatteryOptimizations" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        result.success(pm?.isIgnoringBatteryOptimizations(packageName) ?: true)
                    } else {
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Bridge callbacks from ArgonMediaService to Flutter
        ArgonMediaService.callbackListener = object : ArgonMediaService.ServiceCallbackListener {
            override fun onPlay() {
                runOnUiThread { try { mediaChannel.invokeMethod("onPlay", null) } catch (_: Throwable) {} }
            }
            override fun onPause() {
                runOnUiThread { try { mediaChannel.invokeMethod("onPause", null) } catch (_: Throwable) {} }
            }
            override fun onNext() {
                runOnUiThread { try { mediaChannel.invokeMethod("onNext", null) } catch (_: Throwable) {} }
            }
            override fun onPrevious() {
                runOnUiThread { try { mediaChannel.invokeMethod("onPrevious", null) } catch (_: Throwable) {} }
            }
            override fun onSeekTo(positionMs: Long) {
                runOnUiThread { try { mediaChannel.invokeMethod("onSeekTo", mapOf("positionMs" to positionMs)) } catch (_: Throwable) {} }
            }
            override fun onMediaButtonEvent(event: String) {
                runOnUiThread { try { mediaChannel.invokeMethod("onMediaButtonEvent", mapOf("event" to event)) } catch (_: Throwable) {} }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.app/lifecycle")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setLockscreenMode" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                                    setShowWhenLocked(enabled)
                                    setTurnScreenOn(enabled)
                                } else {
                                    @Suppress("DEPRECATION")
                                    if (enabled) {
                                        window.addFlags(
                                            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                                        )
                                    } else {
                                        window.clearFlags(
                                            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                                        )
                                    }
                                }
                                if (enabled) {
                                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                } else {
                                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                }
                                result.success(true)
                            } catch (e: Throwable) {
                                result.success(false)
                            }
                        }
                    }
                    "updatePlaybackState" -> {
                        // NO-OP: Handled exclusively with full fidelity and real duration by AndroidMediaSessionService
                        result.success(true)
                    }
                    "stopPlaybackService" -> {
                        ArgonMediaService.stopService(applicationContext)
                        result.success(true)
                    }
                    "syncSettings" -> {
                        val stopOnClose = call.argument<Boolean>("stopMusicOnAppClose") ?: true
                        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                        prefs.edit().putBoolean("flutter.stopMusicOnCloseRecents", stopOnClose).apply()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        val updaterChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.app/updater")
        UpdateInstallReceiver.onStatusUpdate = { status, message ->
            runOnUiThread {
                try {
                    updaterChannel.invokeMethod(
                        "onInstallStatus",
                        mapOf("status" to status, "message" to message),
                    )
                } catch (_: Throwable) {}
            }
        }
        updaterChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "canRequestPackageInstalls" -> {
                    val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        packageManager.canRequestPackageInstalls()
                    } else {
                        true
                    }
                    result.success(allowed)
                }
                "openInstallUnknownAppsSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName"),
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    } else {
                        result.success(true)
                    }
                }
                "verifyApkSignatureMatchesInstalled" -> {
                    val apkPath = call.argument<String>("apkPath")
                    if (apkPath.isNullOrBlank()) {
                        result.success(mapOf("matches" to false, "reason" to "Missing APK path."))
                    } else {
                        val check = verifyApkSignatureAgainstInstalled(apkPath)
                        result.success(mapOf("matches" to check.first, "reason" to check.second))
                    }
                }
                "installApkPackageInstaller" -> {
                    val apkPath = call.argument<String>("apkPath")
                    if (apkPath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing apkPath", null)
                    } else {
                        installApkViaPackageInstaller(apkPath, result)
                    }
                }
                "openManualDownloadUrl", "openBrowser" -> {
                    val url = call.argument<String>("url")
                    val uri = if (!url.isNullOrBlank()) {
                        try {
                            Uri.parse(url)
                        } catch (_: Exception) {
                            null
                        }
                    } else {
                        null
                    }
                    if (uri != null && uri.scheme.equals("https", ignoreCase = true) && !uri.host.isNullOrBlank()) {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_URL", "A valid https URL is required", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        createDownloadNotificationChannel()
        val downloadNotificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.app/downloads")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "showProgress" -> {
                        val id = call.argument<String>("id") ?: ""
                        val title = call.argument<String>("title") ?: "Track"
                        val artist = call.argument<String>("artist") ?: "ArgonMusic"
                        val progress = call.argument<Int>("progress") ?: 0
                        val notifId = id.hashCode()

                        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
                            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                        }
                        val pendingIntent = if (launchIntent != null) {
                            PendingIntent.getActivity(
                                this,
                                notifId,
                                launchIntent,
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
                            )
                        } else null

                        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Notification.Builder(this, DOWNLOAD_CHANNEL_ID)
                        } else {
                            @Suppress("DEPRECATION")
                            Notification.Builder(this)
                        }

                        builder.setContentTitle("Downloading $title")
                            .setContentText("Downloading by $artist")
                            .setSmallIcon(android.R.drawable.stat_sys_download)
                            .setOngoing(true)
                            .setOnlyAlertOnce(true)

                        if (pendingIntent != null) {
                            builder.setContentIntent(pendingIntent)
                        }

                        if (progress in 0..100) {
                            builder.setProgress(100, progress, false)
                        } else {
                            builder.setProgress(0, 0, true)
                        }

                        try {
                            downloadNotificationManager.notify(notifId, builder.build())
                        } catch (_: Throwable) {}
                        result.success(true)
                    }
                    "showCompleted" -> {
                        val id = call.argument<String>("id") ?: ""
                        val title = call.argument<String>("title") ?: "Track"
                        val artist = call.argument<String>("artist") ?: "ArgonMusic"
                        val notifId = id.hashCode()

                        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
                            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                        }
                        val pendingIntent = if (launchIntent != null) {
                            PendingIntent.getActivity(
                                this,
                                notifId,
                                launchIntent,
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
                            )
                        } else null

                        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Notification.Builder(this, DOWNLOAD_CHANNEL_ID)
                        } else {
                            @Suppress("DEPRECATION")
                            Notification.Builder(this)
                        }

                        builder.setContentTitle("Downloaded")
                            .setContentText("$title by $artist is ready for offline playback")
                            .setSmallIcon(android.R.drawable.stat_sys_download_done)
                            .setOngoing(false)
                            .setAutoCancel(true)

                        if (pendingIntent != null) {
                            builder.setContentIntent(pendingIntent)
                        }

                        try {
                            downloadNotificationManager.notify(notifId, builder.build())
                        } catch (_: Throwable) {}
                        result.success(true)
                    }
                    "cancel" -> {
                        val id = call.argument<String>("id") ?: ""
                        try {
                            downloadNotificationManager.cancel(id.hashCode())
                        } catch (_: Throwable) {}
                        result.success(true)
                    }
                    "isWifiOrUnmetered" -> {
                        result.success(isWifiOrUnmeteredNetwork())
                    }
                    "scanFile" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath != null) {
                            try {
                                MediaScannerConnection.scanFile(
                                    applicationContext,
                                    arrayOf(filePath),
                                    null
                                ) { path, uri ->
                                    Log.i(TAG, "Scanned media file: $path -> $uri")
                                }
                            } catch (_: Throwable) {}
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        val fileChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.app/file_open")
        fileOpenChannel = fileChannel
        fileChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialFile" -> {
                    val file = pendingOpenFile
                    pendingOpenFile = null
                    result.success(file)
                }
                "getInitialDeepLink" -> {
                    val url = pendingDeepLink
                    pendingDeepLink = null
                    result.success(url)
                }
                else -> result.notImplemented()
            }
        }

        pendingOpenFile?.let { pending ->
            pendingOpenFile = null
            fileChannel.invokeMethod("onFileOpen", pending)
        }
        pendingDeepLink?.let { url ->
            pendingDeepLink = null
            fileChannel.invokeMethod("onDeepLink", url)
        }

        // 5b. Native Sensors Channel for HoloDeck 3D Tilt & Gyroscope Player
        val mainHandler = Handler(Looper.getMainLooper())
        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val preferredTiltSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
            ?: sensorManager?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
            ?: sensorManager?.getDefaultSensor(Sensor.TYPE_GRAVITY)
            ?: sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            ?: sensorManager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.player/sensors")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasGyroscope" -> result.success(preferredTiltSensor != null)
                    else -> result.notImplemented()
                }
            }

        var gyroListener: SensorEventListener? = null
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.player/gyro_stream")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var calibrated = false
                private var baseX = 0.0
                private var baseY = 0.0
                private var integratedX = 0.0
                private var integratedY = 0.0
                private var lastTimestampNs = 0L
                private var lastDispatchMs = 0L

                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    val rotSensor = preferredTiltSensor
                    if (rotSensor == null || sensorManager == null) {
                        events?.endOfStream()
                        return
                    }
                    calibrated = false
                    baseX = 0.0
                    baseY = 0.0
                    integratedX = 0.0
                    integratedY = 0.0
                    lastTimestampNs = 0L
                    lastDispatchMs = 0L

                    val listener = object : SensorEventListener {
                        override fun onSensorChanged(event: SensorEvent) {
                            val nowMs = System.currentTimeMillis()
                            if (nowMs - lastDispatchMs < 16L) return
                            lastDispatchMs = nowMs

                            val type = event.sensor.type
                            var outX = 0.0
                            var outY = 0.0

                            if ((type == Sensor.TYPE_GAME_ROTATION_VECTOR || type == Sensor.TYPE_ROTATION_VECTOR) &&
                                event.values.size >= 3
                            ) {
                                val rawPitch = event.values[0].toDouble()
                                val rawRoll = event.values[1].toDouble()
                                if (!calibrated) {
                                    baseX = rawRoll
                                    baseY = rawPitch
                                    calibrated = true
                                } else {
                                    // Gentle auto-recenter so holding angle feels natural
                                    baseX = baseX * 0.992 + rawRoll * 0.008
                                    baseY = baseY * 0.992 + rawPitch * 0.008
                                }
                                outX = ((rawRoll - baseX) * 4.5).coerceIn(-1.0, 1.0)
                                outY = ((rawPitch - baseY) * 4.5).coerceIn(-1.0, 1.0)
                            } else if ((type == Sensor.TYPE_GRAVITY || type == Sensor.TYPE_ACCELEROMETER) &&
                                event.values.size >= 3
                            ) {
                                val rawX = (-event.values[0] / 9.81).toDouble()
                                val rawY = (event.values[1] / 9.81).toDouble()
                                if (!calibrated) {
                                    baseX = rawX
                                    baseY = rawY
                                    calibrated = true
                                } else {
                                    baseX = baseX * 0.992 + rawX * 0.008
                                    baseY = baseY * 0.992 + rawY * 0.008
                                }
                                outX = ((rawX - baseX) * 3.0).coerceIn(-1.0, 1.0)
                                outY = ((rawY - baseY) * 3.0).coerceIn(-1.0, 1.0)
                            } else if (event.values.size >= 2) {
                                if (lastTimestampNs != 0L) {
                                    val dt = (event.timestamp - lastTimestampNs) / 1_000_000_000.0
                                    integratedX = (integratedX * 0.96 + event.values[1] * dt * 1.6).coerceIn(-1.0, 1.0)
                                    integratedY = (integratedY * 0.96 + event.values[0] * dt * 1.6).coerceIn(-1.0, 1.0)
                                    outX = integratedX
                                    outY = integratedY
                                }
                                lastTimestampNs = event.timestamp
                            } else {
                                return
                            }

                            mainHandler.post {
                                try {
                                    events?.success(listOf(outX, outY))
                                } catch (_: Exception) {}
                            }
                        }

                        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
                    }
                    gyroListener = listener
                    sensorManager.registerListener(listener, rotSensor, SensorManager.SENSOR_DELAY_GAME)
                }

                override fun onCancel(arguments: Any?) {
                    gyroListener?.let { sensorManager?.unregisterListener(it) }
                    gyroListener = null
                }
            })

        // 5c. System Integration Channel (Permissions, Fun Notifications, Driving Detection, Hum Mic Capture, Story Video & Share)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.argonmusic.player/system")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "checkPermissions" -> {
                        result.success(currentPermissionMap())
                    }
                    "requestPermissions" -> {
                        val includeMic = call.argument<Boolean>("includeMic") ?: false
                        val toRequest = mutableListOf<String>()
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                toRequest.add(Manifest.permission.POST_NOTIFICATIONS)
                            }
                            if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_MEDIA_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                                toRequest.add(Manifest.permission.READ_MEDIA_AUDIO)
                            }
                        } else {
                            if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
                                toRequest.add(Manifest.permission.READ_EXTERNAL_STORAGE)
                            }
                            if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.Q &&
                                ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
                            ) {
                                toRequest.add(Manifest.permission.WRITE_EXTERNAL_STORAGE)
                            }
                        }
                        if (includeMic && ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                            toRequest.add(Manifest.permission.RECORD_AUDIO)
                        }
                        if (toRequest.isEmpty()) {
                            result.success(currentPermissionMap())
                        } else {
                            val prev = pendingPermResult
                            pendingPermResult = result
                            prev?.success(currentPermissionMap())
                            try {
                                ActivityCompat.requestPermissions(this, toRequest.toTypedArray(), 9101)
                            } catch (e: Throwable) {
                                pendingPermResult = null
                                result.success(currentPermissionMap())
                            }
                        }
                    }
                    "scheduleFunNotifications" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        ArgonNotificationReceiver.scheduleNext(applicationContext, enabled)
                        result.success(true)
                    }
                    "triggerFunNotificationNow" -> {
                        ArgonNotificationReceiver.showNotificationNow(applicationContext)
                        result.success(true)
                    }
                    "detectDrivingMode" -> {
                        result.success(detectCarOrDrivingMode())
                    }
                    "startHumCapture" -> {
                        val durationMs = (call.argument<Int>("durationMs") ?: 5500).coerceIn(2000, 10000)
                        captureMicPcmSamples(durationMs, result)
                    }
                    "stopHumCapture" -> {
                        humCaptureActive = false
                        result.success(true)
                    }
                    "scanMediaStoreAudio" -> {
                        val folderFilters = call.argument<List<String>>("folders") ?: emptyList()
                        Thread {
                            val tracks = queryMediaStoreAudio(folderFilters)
                            runOnUiThread {
                                result.success(tracks)
                            }
                        }.start()
                    }
                    "pickAndPersistLocalFolder" -> {
                        if (pendingSafFolderResult != null) {
                            result.error("PICKER_BUSY", "Folder picker already active", null)
                        } else {
                            pendingSafFolderResult = result
                            val treeIntent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                                )
                            }
                            try {
                                @Suppress("DEPRECATION")
                                startActivityForResult(treeIntent, 9102)
                            } catch (e: Throwable) {
                                pendingSafFolderResult = null
                                Log.w(TAG, "pickAndPersistLocalFolder unavailable: ${e.message}")
                                result.success(null)
                            }
                        }
                    }
                    "getPersistedSafFolders" -> {
                        result.success(loadPersistedSafFolders())
                    }
                    "removePersistedSafFolder" -> {
                        val folderPath = call.argument<String>("path") ?: ""
                        removePersistedSafFolder(folderPath)
                        result.success(true)
                    }
                    "scanSafAudioFolders" -> {
                        val folderFilters = call.argument<List<String>>("folders") ?: emptyList()
                        Thread {
                            val items = querySafAudioFolders(folderFilters)
                            runOnUiThread {
                                result.success(items)
                            }
                        }.start()
                    }
                    "resolveSafAudioUri" -> {
                        val docUri = call.argument<String>("docUri") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "audio.flac"
                        Thread {
                            val cachedPath = materializeSafUriToCache(docUri, fileName)
                            runOnUiThread {
                                result.success(cachedPath)
                            }
                        }.start()
                    }
                    "extractStoryAudioClip" -> {
                        val input = call.argument<String>("input") ?: ""
                        val outWavPath = call.argument<String>("outWavPath") ?: ""
                        val startMs = (call.argument<Number>("startMs")?.toLong()) ?: 0L
                        val durationMs = (call.argument<Number>("durationMs")?.toLong()) ?: 15000L
                        if (input.isEmpty() || outWavPath.isEmpty()) {
                            result.success(mapOf("ok" to false, "error" to "Missing audio input or output path"))
                        } else {
                            Thread {
                                val res = extractAudioClipWithMediaExtractor(input, outWavPath, startMs, durationMs)
                                runOnUiThread {
                                    result.success(mapOf("ok" to res.first, "error" to (res.second ?: "")))
                                }
                            }.start()
                        }
                    }
                    "createStoryVideo" -> {
                        val imagePath = call.argument<String>("imagePath") ?: ""
                        val wavPath = call.argument<String>("wavPath") ?: ""
                        val outMp4Path = call.argument<String>("outMp4Path") ?: ""
                        val pausedPosMs = (call.argument<Number>("pausedPosMs")?.toLong()) ?: 0L
                        val lyricsJson = call.argument<String>("lyricsJson") ?: "[]"
                        val textMode = call.argument<String>("textMode") ?: "liveLyrics"
                        val quoteText = call.argument<String>("quoteText") ?: ""
                        val accentHex = call.argument<String>("accentHex") ?: "#A855F7"
                        if (imagePath.isEmpty() || wavPath.isEmpty() || outMp4Path.isEmpty()) {
                            result.success(mapOf("ok" to false, "error" to "Missing imagePath/wavPath/outMp4Path"))
                        } else {
                            Thread {
                                try {
                                    val res = createStoryVideoFromImageAndWav(
                                        imagePath = imagePath,
                                        wavPath = wavPath,
                                        outMp4Path = outMp4Path,
                                        pausedPosMs = pausedPosMs,
                                        lyricsJson = lyricsJson,
                                        textMode = textMode,
                                        quoteText = quoteText,
                                        accentHex = accentHex,
                                    )
                                    runOnUiThread {
                                        result.success(mapOf("ok" to res.first, "error" to (res.second ?: "")))
                                    }
                                } catch (e: Exception) {
                                    Log.e(TAG, "createStoryVideo failed: ${e.message}", e)
                                    runOnUiThread {
                                        result.success(mapOf("ok" to false, "error" to (e.message ?: "Unknown encoder exception")))
                                    }
                                }
                            }.start()
                        }
                    }
                    "shareToInstagramStory" -> {
                        val path = call.argument<String>("path") ?: ""
                        val mimeType = call.argument<String>("mimeType") ?: "image/png"
                        val contentUrl = call.argument<String>("contentUrl") ?: ""
                        val bgTop = call.argument<String>("bgTop") ?: "#0A0A12"
                        val bgBottom = call.argument<String>("bgBottom") ?: "#07070B"
                        if (path.isEmpty()) {
                            result.error("ARG_ERROR", "Missing file path", null)
                        } else {
                            try {
                                val srcFile = File(path)
                                if (!srcFile.exists() || srcFile.length() == 0L) {
                                    result.success(false)
                                    return@setMethodCallHandler
                                }
                                val isVideo = mimeType.startsWith("video/")
                                val shareDir = File(cacheDir, "stories").apply { mkdirs() }
                                var finalMime = mimeType
                                val shareFile: File
                                if (isVideo) {
                                    shareFile = File(shareDir, "argon_story_share_${System.currentTimeMillis()}.mp4")
                                    srcFile.copyTo(shareFile, overwrite = true)
                                } else {
                                    // Compose an EXACT 1080x1920 (native 9:16 Instagram Story resolution) high-quality
                                    // JPEG (quality=98) so Instagram's Android importer loads with inSampleSize=1
                                    // (full 1080p sharpness, zero 2x downscale blur from oversized 20:9 PNGs!).
                                    val jpgOut = File(shareDir, "argon_story_1080p_${System.currentTimeMillis()}.jpg")
                                    val composed = composeSharpInstagramStory1080p(srcFile, jpgOut, bgTop, bgBottom)
                                    if (composed) {
                                        shareFile = jpgOut
                                        finalMime = "image/jpeg"
                                    } else {
                                        shareFile = File(shareDir, "argon_story_share_${System.currentTimeMillis()}.png")
                                        srcFile.copyTo(shareFile, overwrite = true)
                                    }
                                }

                                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shareFile)
                                val igIntent = Intent("com.instagram.share.ADD_TO_STORY").apply {
                                    setPackage("com.instagram.android")
                                    setDataAndType(uri, finalMime)
                                    putExtra("source_application", packageName)
                                    if (!isVideo) {
                                        putExtra("top_background_color", bgTop)
                                        putExtra("bottom_background_color", bgBottom)
                                    }
                                    if (contentUrl.isNotEmpty()) putExtra("content_url", contentUrl)
                                    clipData = ClipData.newRawUri("ArgonMusicStory", uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                val canOpen = igIntent.resolveActivity(packageManager) != null || try {
                                    packageManager.getPackageInfo("com.instagram.android", 0)
                                    true
                                } catch (_: Exception) {
                                    false
                                }
                                if (canOpen) {
                                    grantUriPermission("com.instagram.android", uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    startActivity(igIntent)
                                    result.success(true)
                                } else {
                                    result.success(false)
                                }
                            } catch (e: Exception) {
                                Log.w(TAG, "Instagram Story share unavailable: ${e.message}")
                                result.success(false)
                            }
                        }
                    }
                    "shareToApp" -> {
                        val path = call.argument<String>("path") ?: ""
                        val mimeType = call.argument<String>("mimeType") ?: "image/png"
                        val text = call.argument<String>("text") ?: ""
                        val targetPkg = call.argument<String>("targetPackage") ?: ""
                        if (path.isEmpty()) {
                            result.error("ARG_ERROR", "Missing file path", null)
                        } else {
                            try {
                                val srcFile = File(path)
                                if (!srcFile.exists() || srcFile.length() == 0L) {
                                    result.success(false)
                                    return@setMethodCallHandler
                                }
                                val shareDir = File(cacheDir, "stories").apply { mkdirs() }
                                val ext = srcFile.extension.ifEmpty { "png" }
                                val outFile = File(shareDir, "argon_share_${System.currentTimeMillis()}.$ext")
                                srcFile.copyTo(outFile, overwrite = true)
                                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", outFile)
                                val sendIntent = Intent(Intent.ACTION_SEND).apply {
                                    type = mimeType
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    if (text.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                                    clipData = ClipData.newRawUri("ArgonMusicShare", uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    if (targetPkg.isNotEmpty()) setPackage(targetPkg)
                                }
                                if (targetPkg.isNotEmpty() && sendIntent.resolveActivity(packageManager) != null) {
                                    grantUriPermission(targetPkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    startActivity(sendIntent)
                                } else {
                                    sendIntent.setPackage(null)
                                    startActivity(Intent.createChooser(sendIntent, "Share from ArgonMusic"))
                                }
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "shareFile" -> {
                        val path = call.argument<String>("path")
                        val mimeType = call.argument<String>("mimeType") ?: "image/png"
                        val text = call.argument<String>("text") ?: ""
                        if (path.isNullOrEmpty()) {
                            result.error("ARG_ERROR", "Missing file path", null)
                        } else {
                            try {
                                val srcFile = File(path).canonicalFile
                                val cacheRoot = cacheDir.canonicalFile
                                if (!srcFile.exists()) {
                                    result.error("ARG_ERROR", "Shareable file does not exist", null)
                                    return@setMethodCallHandler
                                }
                                val file = if (srcFile.path.startsWith(cacheRoot.path + File.separator) || srcFile == cacheRoot) {
                                    srcFile
                                } else {
                                    val shareDir = File(cacheRoot, "shared_exports").apply { mkdirs() }
                                    val copied = File(shareDir, srcFile.name)
                                    srcFile.copyTo(copied, overwrite = true)
                                    copied
                                }
                                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                                val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                    type = mimeType
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    if (text.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                                    clipData = ClipData.newRawUri("ArgonMusicShare", uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                startActivity(Intent.createChooser(shareIntent, "Share from ArgonMusic"))
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("SHARE_ERROR", e.message, null)
                            }
                        }
                    }
                    "saveImageToGallery" -> {
                        val pngBytes = call.argument<ByteArray>("bytes")
                        val sourcePath = call.argument<String>("sourcePath")
                        val rawName = call.argument<String>("fileName") ?: "ArgonMusic_Card_${System.currentTimeMillis()}.png"
                        val safeName = rawName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                        val finalName = if (safeName.lowercase().endsWith(".png")) safeName else "$safeName.png"
                        Thread {
                            try {
                                val dataBytes = pngBytes ?: if (!sourcePath.isNullOrBlank() && File(sourcePath).exists()) {
                                    File(sourcePath).readBytes()
                                } else null
                                if (dataBytes == null || dataBytes.isEmpty()) {
                                    runOnUiThread { result.success(mapOf("ok" to false, "error" to "Empty image data")) }
                                    return@Thread
                                }
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    val values = android.content.ContentValues().apply {
                                        put(MediaStore.Images.Media.DISPLAY_NAME, finalName)
                                        put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                                        put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/ArgonMusic")
                                        put(MediaStore.Images.Media.IS_PENDING, 1)
                                    }
                                    val resolver = applicationContext.contentResolver
                                    val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                                        ?: throw IllegalStateException("MediaStore insert returned null")
                                    resolver.openOutputStream(uri)?.use { out ->
                                        out.write(dataBytes)
                                        out.flush()
                                    } ?: throw IllegalStateException("Could not open MediaStore output stream")
                                    values.clear()
                                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                                    resolver.update(uri, values, null, null)
                                    runOnUiThread {
                                        result.success(
                                            mapOf(
                                                "ok" to true,
                                                "displayPath" to "Pictures/ArgonMusic/$finalName",
                                                "uri" to uri.toString(),
                                            )
                                        )
                                    }
                                } else {
                                    @Suppress("DEPRECATION")
                                    val picDir = File(
                                        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                                        "ArgonMusic"
                                    ).apply { mkdirs() }
                                    val outFile = File(picDir, finalName)
                                    FileOutputStream(outFile).use { it.write(dataBytes); it.flush() }
                                    MediaScannerConnection.scanFile(
                                        applicationContext,
                                        arrayOf(outFile.absolutePath),
                                        arrayOf("image/png"),
                                        null
                                    )
                                    runOnUiThread {
                                        result.success(
                                            mapOf(
                                                "ok" to true,
                                                "displayPath" to outFile.absolutePath,
                                            )
                                        )
                                    }
                                }
                            } catch (e: Exception) {
                                Log.e(TAG, "saveImageToGallery failed: ${e.message}", e)
                                runOnUiThread {
                                    result.success(mapOf("ok" to false, "error" to (e.message ?: "Save failed")))
                                }
                            }
                        }.start()
                    }
                    "configureBitPerfectDac" -> {
                        val targetRate = call.argument<Int>("sampleRate") ?: 0
                        val bitPerfect = call.argument<Boolean>("bitPerfect") ?: false
                        val res = configureAndroidBitPerfectDac(targetRate, bitPerfect)
                        result.success(res)
                    }
                    "isAndroidTv" -> {
                        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
                        val isTvMode = uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
                        result.success(isTvMode)
                    }
                    "launchVoiceSearch" -> {
                        val prompt = call.argument<String>("prompt") ?: "Search ArgonMusic"
                        try {
                            val voiceIntent = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                                putExtra(
                                    android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                    android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                                )
                                putExtra(android.speech.RecognizerIntent.EXTRA_PROMPT, prompt)
                            }
                            if (voiceIntent.resolveActivity(packageManager) != null) {
                                pendingVoiceSearchResult?.success(null)
                                pendingVoiceSearchResult = result
                                try {
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(voiceIntent, 9103)
                                } catch (e: Throwable) {
                                    pendingVoiceSearchResult = null
                                    throw e
                                }
                            } else {
                                result.success(null)
                            }
                        } catch (e: Throwable) {
                            Log.w(TAG, "launchVoiceSearch note: ${e.message}")
                            result.success(null)
                        }
                    }
                    "consumePendingSearchQuery" -> {
                        val q = pendingSystemSearchQuery
                        pendingSystemSearchQuery = null
                        result.success(q)
                    }
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            try {
                                if (enabled) {
                                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                } else {
                                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                }
                            } catch (e: Throwable) {
                                Log.w(TAG, "setKeepScreenOn note: ${e.message}")
                            }
                        }
                        result.success(true)
                    }
                    "setVideoImmersiveLandscape" -> {
                        val landscape = call.argument<Boolean>("landscape") ?: false
                        val immersive = call.argument<Boolean>("immersive") ?: false
                        runOnUiThread {
                            try {
                                requestedOrientation = if (landscape) {
                                    ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                                } else {
                                    ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                                }
                                val controller = WindowInsetsControllerCompat(window, window.decorView)
                                if (immersive) {
                                    WindowCompat.setDecorFitsSystemWindows(window, false)
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                        val attrs = window.attributes
                                        attrs.layoutInDisplayCutoutMode =
                                            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                                        window.attributes = attrs
                                    }
                                    controller.systemBarsBehavior =
                                        WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                                    controller.hide(WindowInsetsCompat.Type.systemBars())
                                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                } else {
                                    controller.show(WindowInsetsCompat.Type.systemBars())
                                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                }
                            } catch (e: Throwable) {
                                Log.w(TAG, "setVideoImmersiveLandscape note: ${e.message}")
                            }
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun configureAndroidBitPerfectDac(targetSampleRate: Int, bitPerfect: Boolean): Map<String, Any?> {
        return AndroidAudioBridge.configureBitPerfectDac(
            context = applicationContext,
            targetSampleRate = targetSampleRate,
            bitPerfect = bitPerfect,
        )
    }

    private fun createDownloadNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                DOWNLOAD_CHANNEL_ID,
                DOWNLOAD_CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows active download progress and completion for music tracks"
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.createNotificationChannel(channel)
        }
    }

    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingSafFolderResult: MethodChannel.Result? = null
    @Volatile
    private var humCaptureActive: Boolean = false

    private fun safPrefs() = getSharedPreferences("argon_saf_folders", Context.MODE_PRIVATE)

    private fun resolveTreeUriToDisplayPath(treeUri: Uri): String {
        return try {
            val docId = DocumentsContract.getTreeDocumentId(treeUri)
            val colonIdx = docId.indexOf(':')
            if (colonIdx >= 0) {
                val volume = docId.substring(0, colonIdx)
                val rel = docId.substring(colonIdx + 1).trimStart('/')
                if (volume.equals("primary", ignoreCase = true)) {
                    val base = Environment.getExternalStorageDirectory().absolutePath
                    if (rel.isEmpty()) base else "$base/$rel"
                } else {
                    if (rel.isEmpty()) "/storage/$volume" else "/storage/$volume/$rel"
                }
            } else {
                treeUri.toString()
            }
        } catch (_: Exception) {
            treeUri.toString()
        }
    }

    private fun loadPersistedSafFolders(): Map<String, String> {
        val prefs = safPrefs()
        val persistedSet = contentResolver.persistedUriPermissions
            .filter { it.isReadPermission }
            .map { it.uri.toString() }
            .toSet()
        val out = LinkedHashMap<String, String>()
        for ((uriStr, rawPath) in prefs.all) {
            if (rawPath is String && persistedSet.contains(uriStr)) {
                out[rawPath] = uriStr
            }
        }
        // Also recover any persisted tree URI even if not yet stored in prefs
        for (perm in contentResolver.persistedUriPermissions) {
            if (!perm.isReadPermission) continue
            val uriStr = perm.uri.toString()
            if (!prefs.contains(uriStr)) {
                val resolved = resolveTreeUriToDisplayPath(perm.uri)
                prefs.edit().putString(uriStr, resolved).apply()
                out[resolved] = uriStr
            }
        }
        return out
    }

    private fun removePersistedSafFolder(folderPath: String) {
        val norm = folderPath.trim().trimEnd('/').lowercase()
        val prefs = safPrefs()
        val editor = prefs.edit()
        for ((uriStr, rawPath) in prefs.all) {
            if (rawPath is String && rawPath.trim().trimEnd('/').lowercase() == norm) {
                editor.remove(uriStr)
                try {
                    contentResolver.releasePersistableUriPermission(
                        Uri.parse(uriStr),
                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                    )
                } catch (_: Exception) {}
            }
        }
        editor.apply()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 9103) {
            val cb = pendingVoiceSearchResult
            pendingVoiceSearchResult = null
            if (cb == null) return
            if (resultCode == Activity.RESULT_OK && data != null) {
                val matches = data.getStringArrayListExtra(android.speech.RecognizerIntent.EXTRA_RESULTS)
                cb.success(matches?.firstOrNull()?.trim())
            } else {
                cb.success(null)
            }
            return
        }
        if (requestCode == 9102) {
            val cb = pendingSafFolderResult
            pendingSafFolderResult = null
            if (cb == null) return
            val treeUri = data?.data
            if (resultCode != Activity.RESULT_OK || treeUri == null) {
                cb.success(null)
                return
            }
            try {
                contentResolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION
                )
            } catch (e: Exception) {
                Log.w(TAG, "takePersistableUriPermission note: ${e.message}")
            }
            val displayPath = resolveTreeUriToDisplayPath(treeUri)
            safPrefs().edit().putString(treeUri.toString(), displayPath).apply()
            try {
                MediaScannerConnection.scanFile(applicationContext, arrayOf(displayPath), null, null)
            } catch (_: Exception) {}
            cb.success(mapOf("path" to displayPath, "treeUri" to treeUri.toString()))
        }
    }

    private fun isWifiOrUnmeteredNetwork(): Boolean {
        return try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return true
            val network = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(network) ?: return false
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        } catch (_: Throwable) {
            true
        }
    }

    private fun currentPermissionMap(): Map<String, Boolean> {
        val notif = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else {
            NotificationManagerCompat.from(this).areNotificationsEnabled()
        }
        val storage = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> {
                ContextCompat.checkSelfPermission(this, Manifest.permission.READ_MEDIA_AUDIO) == PackageManager.PERMISSION_GRANTED
            }
            Build.VERSION.SDK_INT <= Build.VERSION_CODES.Q -> {
                ContextCompat.checkSelfPermission(this, Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED &&
                    ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
            }
            else -> {
                ContextCompat.checkSelfPermission(this, Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
            }
        }
        val mic = ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        return mapOf("notifications" to notif, "storage" to storage, "mic" to mic)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 9101) {
            pendingPermResult?.success(currentPermissionMap())
            pendingPermResult = null
        }
    }

    private fun detectCarOrDrivingMode(): Map<String, Any> {
        var isCarUi = false
        var carDeviceName: String? = null
        try {
            val uiMode = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
            if (uiMode?.currentModeType == Configuration.UI_MODE_TYPE_CAR) {
                isCarUi = true
            }
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && am != null) {
                val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                val carHints = listOf("car", "auto", "sync", "uconnect", "toyota", "honda", "hyundai", "kia", "suzuki", "maruti", "tata", "mahindra", "ford", "bmw", "audi", "pioneer", "kenwood", "alpine")
                for (dev in outputs) {
                    if (dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO) {
                        val name = dev.productName?.toString()?.trim() ?: ""
                        if (carHints.any { name.lowercase().contains(it) }) {
                            carDeviceName = name
                            break
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        return mapOf(
            "isDriving" to (isCarUi || carDeviceName != null),
            "isCarUi" to isCarUi,
            "deviceName" to (carDeviceName ?: "")
        )
    }

    private fun queryMediaStoreAudio(folderFilters: List<String>): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        try {
            val hasPerm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ContextCompat.checkSelfPermission(this, Manifest.permission.READ_MEDIA_AUDIO) == PackageManager.PERMISSION_GRANTED
            } else {
                ContextCompat.checkSelfPermission(this, Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
            }
            if (!hasPerm) return out

            val normalizedFilters = folderFilters
                .map { it.trim().trimEnd('/').lowercase() }
                .filter { it.isNotEmpty() }

            val projection = arrayOf(
                MediaStore.Audio.Media.DATA,
                MediaStore.Audio.Media.TITLE,
                MediaStore.Audio.Media.ARTIST,
                MediaStore.Audio.Media.ALBUM,
                MediaStore.Audio.Media.DURATION,
                MediaStore.Audio.Media.MIME_TYPE,
                MediaStore.Audio.Media.DISPLAY_NAME
            )
            val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0 OR " +
                "LOWER(${MediaStore.Audio.Media.DATA}) LIKE '%.flac' OR " +
                "LOWER(${MediaStore.Audio.Media.DATA}) LIKE '%.alac' OR " +
                "LOWER(${MediaStore.Audio.Media.DATA}) LIKE '%.wav' OR " +
                "LOWER(${MediaStore.Audio.Media.DATA}) LIKE '%.opus' OR " +
                "${MediaStore.Audio.Media.MIME_TYPE} LIKE 'audio/%'"

            contentResolver.query(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                projection,
                selection,
                null,
                "${MediaStore.Audio.Media.TITLE} ASC"
            )?.use { cursor ->
                val dataIdx = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)
                val titleIdx = cursor.getColumnIndex(MediaStore.Audio.Media.TITLE)
                val artistIdx = cursor.getColumnIndex(MediaStore.Audio.Media.ARTIST)
                val albumIdx = cursor.getColumnIndex(MediaStore.Audio.Media.ALBUM)
                val durIdx = cursor.getColumnIndex(MediaStore.Audio.Media.DURATION)
                val mimeIdx = cursor.getColumnIndex(MediaStore.Audio.Media.MIME_TYPE)

                while (cursor.moveToNext()) {
                    val filePath = if (dataIdx >= 0) cursor.getString(dataIdx) else null
                    if (filePath.isNullOrBlank()) continue
                    val lowerPath = filePath.lowercase()
                    if (normalizedFilters.isNotEmpty() &&
                        normalizedFilters.none { lowerPath.startsWith("$it/") || lowerPath == it }
                    ) {
                        continue
                    }
                    out.add(
                        mapOf(
                            "path" to filePath,
                            "title" to (if (titleIdx >= 0) cursor.getString(titleIdx) else null),
                            "artist" to (if (artistIdx >= 0) cursor.getString(artistIdx) else null),
                            "album" to (if (albumIdx >= 0) cursor.getString(albumIdx) else null),
                            "durationMs" to (if (durIdx >= 0) cursor.getLong(durIdx) else 0L),
                            "mimeType" to (if (mimeIdx >= 0) cursor.getString(mimeIdx) else null)
                        )
                    )
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "queryMediaStoreAudio failed: ${e.message}")
        }
        return out
    }

    private fun querySafAudioFolders(folderFilters: List<String>): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val audioExts = setOf("flac", "alac", "wav", "mp3", "aac", "ogg", "opus", "m4a", "dsf", "dff")
        val artNames = setOf("cover.jpg", "folder.jpg", "cover.png", "folder.png", "front.jpg", "artwork.jpg")

        val persisted = loadPersistedSafFolders()
        if (persisted.isEmpty()) return out

        val normalizedFilters = folderFilters
            .map { it.trim().trimEnd('/').lowercase() }
            .filter { it.isNotEmpty() }

        for ((rootDisplayPath, treeUriStr) in persisted) {
            val normRoot = rootDisplayPath.trim().trimEnd('/').lowercase()
            if (normalizedFilters.isNotEmpty() &&
                normalizedFilters.none { f -> normRoot == f || normRoot.startsWith("$f/") || f.startsWith("$normRoot/") }
            ) {
                continue
            }

            try {
                val treeUri = Uri.parse(treeUriStr)
                val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
                val queue = ArrayDeque<Pair<String, String>>()
                queue.addLast(Pair(rootDocId, rootDisplayPath.trimEnd('/')))
                val visited = HashSet<String>()

                while (queue.isNotEmpty()) {
                    val (docId, currentDirPath) = queue.removeFirst()
                    if (!visited.add(docId)) continue

                    val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, docId)
                    val proj = arrayOf(
                        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                        DocumentsContract.Document.COLUMN_MIME_TYPE
                    )

                    val dirAudioEntries = ArrayList<Triple<String, String, Uri>>()
                    val dirLrcByBase = HashMap<String, String>()
                    var dirArtUri: String? = null

                    contentResolver.query(childrenUri, proj, null, null, null)?.use { cursor ->
                        val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                        val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                        val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                        while (cursor.moveToNext()) {
                            val childId = if (idIdx >= 0) cursor.getString(idIdx) else null
                            val name = if (nameIdx >= 0) cursor.getString(nameIdx) else null
                            val mime = if (mimeIdx >= 0) cursor.getString(mimeIdx) else ""
                            if (childId.isNullOrBlank() || name.isNullOrBlank()) continue

                            if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                                queue.addLast(Pair(childId, "$currentDirPath/$name"))
                                continue
                            }

                            val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, childId)
                            val lowerName = name.lowercase()
                            val dot = lowerName.lastIndexOf('.')
                            val ext = if (dot >= 0 && dot + 1 < lowerName.length) lowerName.substring(dot + 1) else ""
                            val base = if (dot > 0) lowerName.substring(0, dot) else lowerName

                            if (audioExts.contains(ext) || mime.startsWith("audio/")) {
                                dirAudioEntries.add(Triple(name, "$currentDirPath/$name", docUri))
                            } else if (ext == "lrc") {
                                dirLrcByBase[base] = docUri.toString()
                            } else if (dirArtUri == null && artNames.contains(lowerName)) {
                                dirArtUri = docUri.toString()
                            }
                        }
                    }

                    for ((name, posixPath, docUri) in dirAudioEntries) {
                        val dot = name.lastIndexOf('.')
                        val baseLower = (if (dot > 0) name.substring(0, dot) else name).lowercase()
                        val directReadable = try {
                            val f = File(posixPath)
                            f.exists() && f.canRead()
                        } catch (_: Exception) {
                            false
                        }
                        out.add(
                            mapOf(
                                "path" to posixPath,
                                "directReadable" to directReadable,
                                "docUri" to docUri.toString(),
                                "lrcUri" to dirLrcByBase[baseLower],
                                "coverUri" to dirArtUri,
                                "folderPath" to rootDisplayPath,
                                "fileName" to name,
                                "dirName" to File(currentDirPath).name
                            )
                        )
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "querySafAudioFolders note for $rootDisplayPath: ${e.message}")
            }
        }
        return out
    }

    private fun materializeSafUriToCache(docUriStr: String, fileName: String): String? {
        if (docUriStr.isBlank()) return null
        return try {
            val cacheDir = File(cacheDir, "saf_audio").apply { mkdirs() }
            val safeName = fileName.replace(Regex("[^A-Za-z0-9._-]"), "_")
            val hash = docUriStr.hashCode().toUInt().toString(16)
            val destFile = File(cacheDir, "${hash}_$safeName")
            if (destFile.exists() && destFile.length() > 0L) {
                return destFile.absolutePath
            }
            val tmpFile = File(cacheDir, "${hash}_$safeName.part")
            contentResolver.openInputStream(Uri.parse(docUriStr))?.use { input ->
                java.io.FileOutputStream(tmpFile).use { output ->
                    val buf = ByteArray(32768)
                    var read: Int
                    while (input.read(buf).also { read = it } != -1) {
                        output.write(buf, 0, read)
                    }
                }
            }
            if (tmpFile.exists() && tmpFile.length() > 0L) {
                if (destFile.exists()) destFile.delete()
                tmpFile.renameTo(destFile)
                destFile.absolutePath
            } else {
                tmpFile.delete()
                null
            }
        } catch (e: Exception) {
            Log.w(TAG, "materializeSafUriToCache error: ${e.message}")
            null
        }
    }

    private fun captureMicPcmSamples(durationMs: Int, result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            result.error("MIC_PERMISSION_DENIED", "Microphone permission required for HumSearch", null)
            return
        }
        val sampleRate = 16000
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(4096)
        humCaptureActive = true
        Thread {
            var recorder: AudioRecord? = null
            try {
                recorder = AudioRecord(
                    MediaRecorder.AudioSource.MIC,
                    sampleRate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    minBuf * 2
                )
                if (recorder.state != AudioRecord.STATE_INITIALIZED) {
                    runOnUiThread { result.error("MIC_INIT_FAILED", "AudioRecord init failed", null) }
                    return@Thread
                }
                val targetSamples = (sampleRate * durationMs) / 1000
                val collected = ArrayList<Int>(targetSamples)
                val chunk = ShortArray(1024)
                recorder.startRecording()
                while (humCaptureActive && collected.size < targetSamples) {
                    val read = recorder.read(chunk, 0, chunk.size)
                    if (read > 0) {
                        for (i in 0 until read) {
                            collected.add(chunk[i].toInt())
                        }
                    }
                }
                recorder.stop()
                runOnUiThread { result.success(collected) }
            } catch (e: Exception) {
                runOnUiThread { result.error("MIC_READ_ERROR", e.message, null) }
            } finally {
                humCaptureActive = false
                try { recorder?.release() } catch (_: Exception) {}
            }
        }.start()
    }

    override fun onDestroy() {
        fileOpenChannel = null
        ArgonMediaService.callbackListener = null
        UpdateInstallReceiver.onStatusUpdate = null
        pendingPermResult = null
        pendingSafFolderResult = null
        pendingVoiceSearchResult = null
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val stopOnClose = prefs.getBoolean("flutter.stopMusicOnCloseRecents", true)
        if (stopOnClose && isFinishing) {
            ArgonMediaService.stopService(applicationContext)
        }
        if (isFinishing) {
            DiscordSocialBridge.shutdown()
        }
        super.onDestroy()
    }

    override fun dispatchKeyEvent(event: KeyEvent?): Boolean {
        if (event != null) {
            val code = event.keyCode
            val isMediaKey = code == KeyEvent.KEYCODE_HEADSETHOOK ||
                code == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE ||
                code == KeyEvent.KEYCODE_MEDIA_PLAY ||
                code == KeyEvent.KEYCODE_MEDIA_PAUSE ||
                code == KeyEvent.KEYCODE_MEDIA_NEXT ||
                code == KeyEvent.KEYCODE_MEDIA_PREVIOUS ||
                code == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD ||
                code == KeyEvent.KEYCODE_MEDIA_REWIND
            if (isMediaKey) {
                // Consume both ACTION_UP and repeats so system MediaSession doesn't double-toggle after ACTION_DOWN
                if (event.action == KeyEvent.ACTION_UP || event.repeatCount > 0) {
                    return true
                }
                if (event.action == KeyEvent.ACTION_DOWN) {
                    val active = ArgonMediaService.activeInstance
                    if (active != null) {
                        active.mainHandler.post {
                            when (code) {
                                KeyEvent.KEYCODE_HEADSETHOOK -> active.handleHeadsetHookFromReceiver()
                                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> active.handleTogglePlayPause()
                                KeyEvent.KEYCODE_MEDIA_PLAY -> active.handlePlay()
                                KeyEvent.KEYCODE_MEDIA_PAUSE -> if (active.isPlaying) active.handlePause() else active.handlePlay()
                                KeyEvent.KEYCODE_MEDIA_NEXT -> active.handleNext()
                                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> active.handlePrevious()
                                KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> active.handleFastForward()
                                KeyEvent.KEYCODE_MEDIA_REWIND -> active.handleRewind()
                            }
                        }
                        return true
                    }
                    val actionStr = when (code) {
                        KeyEvent.KEYCODE_HEADSETHOOK,
                        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> ArgonMediaService.ACTION_TOGGLE_PLAY_PAUSE
                        KeyEvent.KEYCODE_MEDIA_PLAY -> ArgonMediaService.ACTION_PLAY
                        KeyEvent.KEYCODE_MEDIA_PAUSE -> ArgonMediaService.ACTION_PAUSE
                        KeyEvent.KEYCODE_MEDIA_NEXT -> ArgonMediaService.ACTION_NEXT
                        else -> ArgonMediaService.ACTION_PREV
                    }
                    startService(Intent(applicationContext, ArgonMediaService::class.java).apply {
                        action = actionStr
                    })
                    return true
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun setupAndroidCrashHandler() {
        val defaultHandler = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            try {
                val timestamp = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).format(Date())
                val sw = StringWriter()
                throwable.printStackTrace(PrintWriter(sw))
                val stackTraceString = sw.toString()

                val logEntry = buildString {
                    append("[$timestamp UTC] [ANDROID_JVM_FATAL] Thread: ${thread.name} (${thread.id})\n")
                    append("Exception: ${throwable.javaClass.name}: ${throwable.message}\n")
                    append(stackTraceString)
                    append("\n------------------------------------------------------------\n")
                }

                writeCrashLogEntry(logEntry)
            } catch (e: Exception) {
                Log.e(TAG, "Failed writing JVM fatal crash log", e)
            } finally {
                defaultHandler?.uncaughtException(thread, throwable)
            }
        }
    }

    private fun checkAndLogPreviousAnr() {
        try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return
            val errList = am.processesInErrorState ?: return
            val myPid = android.os.Process.myPid()

            for (proc in errList) {
                if (proc.pid == myPid || proc.processName.contains("argonmusic")) {
                    val timestamp = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).format(Date())
                    val conditionStr = when (proc.condition) {
                        ActivityManager.ProcessErrorStateInfo.CRASHED -> "CRASHED"
                        ActivityManager.ProcessErrorStateInfo.NOT_RESPONDING -> "ANR_NOT_RESPONDING"
                        else -> "UNKNOWN_ERROR_${proc.condition}"
                    }

                    val logEntry = buildString {
                        append("[$timestamp UTC] [ANDROID_PROCESS_ERROR] Condition: $conditionStr\n")
                        append("Process: ${proc.processName} (PID: ${proc.pid})\n")
                        append("Short Message: ${proc.shortMsg}\n")
                        if (!proc.longMsg.isNullOrEmpty()) {
                            append("Long Message: ${proc.longMsg}\n")
                        }
                        if (!proc.stackTrace.isNullOrEmpty()) {
                            append("StackTrace:\n${proc.stackTrace}\n")
                        }
                        append("------------------------------------------------------------\n")
                    }

                    writeCrashLogEntry(logEntry)
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "checkAndLogPreviousAnr note: ${e.message}")
        }
    }

    private fun writeCrashLogEntry(entry: String) {
        val candidates = listOfNotNull(
            filesDir?.resolve("logs/crash.log"),
            getExternalFilesDir(null)?.resolve("logs/crash.log")
        )

        for (file in candidates) {
            try {
                file.parentFile?.mkdirs()
                FileWriter(file, true).use { writer ->
                    writer.write(entry)
                    writer.flush()
                }
            } catch (e: Exception) {
                Log.w(TAG, "Failed writing to ${file.absolutePath}: ${e.message}")
            }
        }
    }

    private fun resampleStereoPcm16(
        src: ShortArray,
        srcFrames: Int,
        srcRate: Int,
        srcChannels: Int,
        dstRate: Int,
    ): ByteArray {
        val dstFrames = if (srcRate == dstRate) {
            srcFrames
        } else {
            ((srcFrames.toLong() * dstRate.toLong()) / srcRate.toLong()).toInt().coerceAtLeast(1)
        }
        val out = ByteArray(dstFrames * 4)
        val outBb = ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN)
        val ratio = if (srcFrames > 1 && dstFrames > 1) {
            (srcFrames - 1).toDouble() / (dstFrames - 1).toDouble()
        } else {
            1.0
        }
        val chCount = srcChannels.coerceAtLeast(1)
        for (i in 0 until dstFrames) {
            val srcPos = if (srcRate == dstRate) i.toDouble() else i * ratio
            val idx0 = srcPos.toInt().coerceIn(0, (srcFrames - 1).coerceAtLeast(0))
            val idx1 = (idx0 + 1).coerceIn(0, (srcFrames - 1).coerceAtLeast(0))
            val frac = (srcPos - idx0).toFloat()

            val base0 = idx0 * chCount
            val base1 = idx1 * chCount
            val l0 = src[base0].toFloat()
            val l1 = src[base1].toFloat()
            val r0 = if (chCount >= 2) src[base0 + 1].toFloat() else l0
            val r1 = if (chCount >= 2) src[base1 + 1].toFloat() else l1

            val l = (l0 + (l1 - l0) * frac).toInt().coerceIn(-32768, 32767).toShort()
            val r = (r0 + (r1 - r0) * frac).toInt().coerceIn(-32768, 32767).toShort()
            outBb.putShort(l)
            outBb.putShort(r)
        }
        return out
    }

    private fun extractAudioClipWithMediaExtractor(
        input: String,
        outWavPath: String,
        startMs: Long,
        durationMs: Long,
    ): Pair<Boolean, String?> {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            when {
                input.startsWith("content://") -> {
                    extractor.setDataSource(applicationContext, Uri.parse(input), null)
                }
                input.startsWith("http://") || input.startsWith("https://") -> {
                    val headers = mapOf(
                        "User-Agent" to "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"
                    )
                    extractor.setDataSource(input, headers)
                }
                else -> extractor.setDataSource(input)
            }

            var audioTrackIdx = -1
            var trackFormat: MediaFormat? = null
            var mime = ""
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val m = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (m.startsWith("audio/")) {
                    audioTrackIdx = i
                    trackFormat = fmt
                    mime = m
                    break
                }
            }
            if (audioTrackIdx < 0 || trackFormat == null) {
                return Pair(false, "No audio track found in media source")
            }

            extractor.selectTrack(audioTrackIdx)
            val targetStartUs = (startMs.coerceAtLeast(0L)) * 1000L
            if (targetStartUs > 0L) {
                extractor.seekTo(targetStartUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            }

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(trackFormat, null, null, 0)
            codec.start()

            var sampleRate = trackFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE).coerceIn(8000, 192000)
            var channels = trackFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceIn(1, 8)
            var pcmEncoding = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                trackFormat.containsKey(MediaFormat.KEY_PCM_ENCODING)
            ) {
                trackFormat.getInteger(MediaFormat.KEY_PCM_ENCODING)
            } else {
                AudioFormat.ENCODING_PCM_16BIT
            }

            val clippedDurMs = durationMs.coerceIn(2000L, 20000L)
            val collected = ArrayList<Short>()
            val info = MediaCodec.BufferInfo()
            var sawInputEos = false
            var sawOutputEos = false
            var startedCapture = targetStartUs == 0L
            var captureLimitSamples = ((sampleRate.toLong() * clippedDurMs) / 1000L).toInt() * channels
            var idleCount = 0

            while (!sawOutputEos && collected.size < captureLimitSamples && idleCount < 350) {
                var didWork = false
                if (!sawInputEos) {
                    val inIdx = codec.dequeueInputBuffer(8_000)
                    if (inIdx >= 0) {
                        didWork = true
                        val inBuf = codec.getInputBuffer(inIdx)
                        val sampleSize = if (inBuf != null) extractor.readSampleData(inBuf, 0) else -1
                        if (sampleSize < 0) {
                            codec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            sawInputEos = true
                        } else {
                            val ptsUs = extractor.sampleTime.coerceAtLeast(0L)
                            codec.queueInputBuffer(inIdx, 0, sampleSize, ptsUs, 0)
                            extractor.advance()
                        }
                    }
                }

                val outIdx = codec.dequeueOutputBuffer(info, 8_000)
                when {
                    outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        didWork = true
                        val newFmt = codec.outputFormat
                        if (newFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = newFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE).coerceIn(8000, 192000)
                        }
                        if (newFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channels = newFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceIn(1, 8)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && newFmt.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                            pcmEncoding = newFmt.getInteger(MediaFormat.KEY_PCM_ENCODING)
                        }
                        captureLimitSamples = ((sampleRate.toLong() * clippedDurMs) / 1000L).toInt() * channels
                    }
                    outIdx >= 0 -> {
                        didWork = true
                        val outBuf = codec.getOutputBuffer(outIdx)
                        if (outBuf != null && info.size > 0) {
                            if (!startedCapture && info.presentationTimeUs + 150_000L >= targetStartUs) {
                                startedCapture = true
                            }
                            if (startedCapture) {
                                outBuf.position(info.offset)
                                outBuf.limit(info.offset + info.size)
                                val slice = ByteArray(info.size)
                                outBuf.get(slice)
                                val bb = ByteBuffer.wrap(slice).order(ByteOrder.LITTLE_ENDIAN)
                                when (pcmEncoding) {
                                    AudioFormat.ENCODING_PCM_FLOAT -> {
                                        val count = slice.size / 4
                                        for (k in 0 until count) {
                                            if (collected.size >= captureLimitSamples) break
                                            val f = bb.float.coerceIn(-1f, 1f)
                                            collected.add((f * 32767f).toInt().coerceIn(-32768, 32767).toShort())
                                        }
                                    }
                                    AudioFormat.ENCODING_PCM_8BIT -> {
                                        for (b in slice) {
                                            if (collected.size >= captureLimitSamples) break
                                            val s = (((b.toInt() and 0xFF) - 128) shl 8).toShort()
                                            collected.add(s)
                                        }
                                    }
                                    else -> {
                                        val count = slice.size / 2
                                        for (k in 0 until count) {
                                            if (collected.size >= captureLimitSamples) break
                                            collected.add(bb.short)
                                        }
                                    }
                                }
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            sawOutputEos = true
                        }
                    }
                }
                idleCount = if (didWork) 0 else idleCount + 1
            }

            if (collected.size < channels * sampleRate / 4) {
                return Pair(false, "Decoded clip too short from source")
            }

            val targetRate = if (sampleRate == 48000) 48000 else 44100
            val srcArr = ShortArray(collected.size) { collected[it] }
            val pcmOut = resampleStereoPcm16(
                src = srcArr,
                srcFrames = srcArr.size / channels,
                srcRate = sampleRate,
                srcChannels = channels,
                dstRate = targetRate,
            )

            val dataBytes = pcmOut.size
            val hdr = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN).apply {
                put("RIFF".toByteArray(Charsets.US_ASCII))
                putInt(dataBytes + 36)
                put("WAVE".toByteArray(Charsets.US_ASCII))
                put("fmt ".toByteArray(Charsets.US_ASCII))
                putInt(16)
                putShort(1)
                putShort(2)
                putInt(targetRate)
                putInt(targetRate * 4)
                putShort(4)
                putShort(16)
                put("data".toByteArray(Charsets.US_ASCII))
                putInt(dataBytes)
            }.array()

            FileOutputStream(outWavPath).use { fos ->
                fos.write(hdr)
                fos.write(pcmOut)
                fos.flush()
            }
            return Pair(true, null)
        } catch (e: Exception) {
            Log.e(TAG, "extractAudioClipWithMediaExtractor failed: ${e.message}", e)
            return Pair(false, e.message ?: "Android MediaExtractor decode failed")
        } finally {
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun compileGlShader(type: Int, src: String): Int {
        val shader = GLES20.glCreateShader(type)
        GLES20.glShaderSource(shader, src)
        GLES20.glCompileShader(shader)
        val status = IntArray(1)
        GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, status, 0)
        if (status[0] == 0) {
            val log = GLES20.glGetShaderInfoLog(shader)
            GLES20.glDeleteShader(shader)
            throw RuntimeException("GL shader error: $log")
        }
        return shader
    }

    private fun createStoryVideoFromImageAndWav(
        imagePath: String,
        wavPath: String,
        outMp4Path: String,
        pausedPosMs: Long = 0L,
        lyricsJson: String = "[]",
        textMode: String = "liveLyrics",
        quoteText: String = "",
        accentHex: String = "#A855F7",
    ): Pair<Boolean, String?> {
        val rawBmp = BitmapFactory.decodeFile(imagePath)
            ?: return Pair(false, "Failed to decode captured poster PNG")
        val width = 544
        val height = 960
        val bgBmp = Bitmap.createScaledBitmap(rawBmp, width, height, true)
        if (bgBmp != rawBmp) rawBmp.recycle()

        val wavBytes = try {
            File(wavPath).readBytes()
        } catch (e: Exception) {
            bgBmp.recycle()
            return Pair(false, "Could not read audio clip WAV: ${e.message}")
        }
        if (wavBytes.size < 44) {
            bgBmp.recycle()
            return Pair(false, "Extracted audio WAV header invalid")
        }

        var rawRate = 44100
        var rawChannels = 2
        var pcmOffset = 44
        var pcmLength = wavBytes.size - 44
        val bb = ByteBuffer.wrap(wavBytes).order(ByteOrder.LITTLE_ENDIAN)
        var pos = 12
        while (pos + 8 <= wavBytes.size) {
            val id = String(wavBytes, pos, 4, Charsets.US_ASCII)
            val chunkSize = bb.getInt(pos + 4)
            if (id == "fmt " && pos + 24 <= wavBytes.size) {
                rawChannels = bb.getShort(pos + 10).toInt().coerceIn(1, 2)
                rawRate = bb.getInt(pos + 12).coerceIn(8000, 192000)
            } else if (id == "data") {
                pcmOffset = pos + 8
                pcmLength = chunkSize.coerceAtMost(wavBytes.size - pcmOffset)
                break
            }
            pos += 8 + chunkSize + (chunkSize and 1)
        }
        if (pcmLength <= 4) {
            bgBmp.recycle()
            return Pair(false, "Extracted WAV contains zero PCM samples")
        }

        // Normalize PCM cleanly to 44100/48000 Hz Stereo so MediaCodec AAC never rejects 96kHz/mono streams
        val targetRate = if (rawRate == 48000) 48000 else 44100
        val srcSampleCount = pcmLength / 2
        val srcShorts = ShortArray(srcSampleCount)
        val pcmBb = ByteBuffer.wrap(wavBytes, pcmOffset, srcSampleCount * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until srcSampleCount) {
            srcShorts[i] = pcmBb.short
        }
        val normalizedPcm = if (rawRate == targetRate && rawChannels == 2) {
            wavBytes.copyOfRange(pcmOffset, pcmOffset + srcSampleCount * 2)
        } else {
            resampleStereoPcm16(
                src = srcShorts,
                srcFrames = srcSampleCount / rawChannels,
                srcRate = rawRate,
                srcChannels = rawChannels,
                dstRate = targetRate,
            )
        }

        val parsedLyrics = ArrayList<Pair<Long, String>>()
        try {
            val arr = JSONArray(lyricsJson)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val t = obj.optString("text", "").trim()
                if (t.isNotEmpty()) {
                    parsedLyrics.add(Pair(obj.optLong("startMs", 0L), t))
                }
            }
        } catch (_: Exception) {}

        val accentColor = try { Color.parseColor(accentHex) } catch (_: Exception) { Color.parseColor("#A855F7") }
        val bytesPerSec = targetRate * 4
        val totalDurationUs = ((normalizedPcm.size.toLong() * 1_000_000L) / bytesPerSec.toLong()).coerceIn(2_000_000L, 15_000_000L)
        val totalPcmToEncode = ((totalDurationUs * bytesPerSec.toLong()) / 1_000_000L).toInt().coerceAtMost(normalizedPcm.size)

        val workBmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(workBmp)

        val eqPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accentColor }
        val stageBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(120, 8, 8, 16)
        }
        val activeGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(46, Color.red(accentColor), Color.green(accentColor), Color.blue(accentColor))
        }
        val pillAccentPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accentColor }
        val progressBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(65, 255, 255, 255) }
        val progressFgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accentColor }
        val prevLyricPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(125, 225, 228, 240)
            textSize = 18.5f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.NORMAL)
        }
        val nextLyricPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(165, 232, 234, 246)
            textSize = 19.5f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val activeLyricPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 24.5f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            setShadowLayer(10f, 0f, 2f, Color.argb(190, 0, 0, 0))
        }
        val quotePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 24f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD_ITALIC)
            setShadowLayer(10f, 0f, 2f, Color.argb(190, 0, 0, 0))
        }
        val timePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(225, 242, 244, 255)
            textSize = 17.5f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        val hintPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = accentColor
            textSize = 15f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            letterSpacing = 0.08f
        }

        fun formatTimeMs(ms: Long): String {
            val sec = (ms / 1000L).coerceAtLeast(0L)
            return "${sec / 60}:${(sec % 60).toString().padStart(2, '0')}"
        }

        fun drawTextBlock(text: String, paint: TextPaint, leftX: Float, topY: Float, maxWidth: Int, maxLines: Int = 2): Float {
            if (text.isEmpty()) return 0f
            val sl = StaticLayout.Builder.obtain(text, 0, text.length, paint, maxWidth)
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setMaxLines(maxLines)
                .build()
            canvas.save()
            canvas.translate(leftX, topY)
            sl.draw(canvas)
            canvas.restore()
            return sl.height.toFloat()
        }

        val fps = 15
        val frameDurationUs = 1_000_000L / fps

        fun renderFrameAt(frameIdx: Int, totalFrames: Int) {
            val songTimeMs = pausedPosMs + (frameIdx.toLong() * 1000L) / fps.toLong()
            val tSec = frameIdx.toDouble() / fps.toDouble()
            canvas.drawBitmap(bgBmp, 0f, 0f, null)

            // 1. Beat-reactive animated spectrum strip above lyric stage
            val barCount = 26
            val barW = 6.5f
            val gap = 6f
            val startX = (width - (barCount * (barW + gap) - gap)) / 2f
            val baseBottomY = 556f
            for (b in 0 until barCount) {
                val wave = 0.55 * sin(tSec * 7.2 + b * 0.48) + 0.45 * sin(tSec * 11.4 - b * 0.31)
                val amp = (0.22 + 0.78 * abs(wave)).toFloat()
                val barH = 7f + amp * 32f
                val left = startX + b * (barW + gap)
                eqPaint.alpha = (175 + (amp * 80).toInt()).coerceAtMost(255)
                canvas.drawRoundRect(RectF(left, baseBottomY - barH, left + barW, baseBottomY), 4f, 4f, eqPaint)
            }

            // 2. Clipped animated continuing lyric stage
            val stageTop = 568f
            val stageBottom = 736f
            canvas.drawRoundRect(
                RectF(28f, stageTop, (width - 28).toFloat(), stageBottom),
                18f,
                18f,
                stageBgPaint,
            )

            canvas.save()
            canvas.clipRect(32f, stageTop + 4f, (width - 32).toFloat(), stageBottom - 4f)
            val textWidth = width - 92
            val leftTextX = 48f

            if (textMode == "liveLyrics" && parsedLyrics.isNotEmpty()) {
                var activeIdx = 0
                for (i in parsedLyrics.indices) {
                    if (parsedLyrics[i].first <= songTimeMs) activeIdx = i else break
                }
                val lineStartMs = parsedLyrics[activeIdx].first
                val nextLineStartMs = if (activeIdx + 1 < parsedLyrics.size) {
                    parsedLyrics[activeIdx + 1].first
                } else {
                    lineStartMs + 4200L
                }
                val elapsedInLine = (songTimeMs - lineStartMs).coerceAtLeast(0L)
                val lineDur = (nextLineStartMs - lineStartMs).coerceIn(1200L, 7000L)

                // Smooth ease-out upward glide over the first 380ms of a line switch
                val slideNorm = (elapsedInLine.toFloat() / 380f).coerceIn(0f, 1f)
                val easeOut = 1f - (1f - slideNorm).pow(3)
                val slideDy = (1f - easeOut) * 32f

                val karaokeFrac = (elapsedInLine.toFloat() / lineDur.toFloat()).coerceIn(0.10f, 1f)
                activeLyricPaint.shader = LinearGradient(
                    leftTextX,
                    0f,
                    leftTextX + textWidth * karaokeFrac,
                    0f,
                    intArrayOf(accentColor, Color.WHITE),
                    floatArrayOf(0.82f, 1.0f),
                    Shader.TileMode.CLAMP,
                )

                var cursorY = stageTop + 14f + slideDy
                if (activeIdx > 0) {
                    prevLyricPaint.alpha = (130 * (0.4f + 0.6f * easeOut)).toInt().coerceIn(50, 150)
                    val hPrev = drawTextBlock(parsedLyrics[activeIdx - 1].second, prevLyricPaint, leftTextX, cursorY, textWidth, 1)
                    cursorY += hPrev + 8f
                }

                // Active spotlight backing card + accent left bar
                val activeText = parsedLyrics[activeIdx].second
                val activeLayout = StaticLayout.Builder.obtain(activeText, 0, activeText.length, activeLyricPaint, textWidth)
                    .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                    .setMaxLines(2)
                    .build()
                canvas.drawRoundRect(
                    RectF(36f, cursorY - 6f, (width - 36).toFloat(), cursorY + activeLayout.height + 6f),
                    12f,
                    12f,
                    activeGlowPaint,
                )
                canvas.drawRoundRect(
                    RectF(38f, cursorY + 2f, 43f, cursorY + activeLayout.height - 2f),
                    3f,
                    3f,
                    pillAccentPaint,
                )
                canvas.save()
                canvas.translate(leftTextX, cursorY)
                activeLayout.draw(canvas)
                canvas.restore()
                cursorY += activeLayout.height + 10f

                if (activeIdx + 1 < parsedLyrics.size) {
                    val hNext = drawTextBlock(parsedLyrics[activeIdx + 1].second, nextLyricPaint, leftTextX, cursorY, textWidth, 1)
                    cursorY += hNext + 6f
                }
                if (activeIdx + 2 < parsedLyrics.size && cursorY < stageBottom - 20f) {
                    prevLyricPaint.alpha = 110
                    drawTextBlock(parsedLyrics[activeIdx + 2].second, prevLyricPaint, leftTextX, cursorY, textWidth, 1)
                }
            } else if ((textMode == "customQuote" || textMode == "singleLyric") && quoteText.isNotEmpty()) {
                val formatted = if (textMode == "customQuote" && !quoteText.startsWith("\"")) "\"$quoteText\"" else quoteText
                val pulseAlpha = (210 + (45 * sin(tSec * 2.5)).toInt()).coerceIn(170, 255)
                quotePaint.alpha = pulseAlpha
                drawTextBlock("FEATURED LINE", TextPaint(hintPaint), leftTextX, stageTop + 18f, textWidth, 1)
                drawTextBlock(formatted, quotePaint, leftTextX, stageTop + 44f, textWidth, 3)
            } else {
                val pulseAlpha = (180 + (65 * sin(tSec * 3.0)).toInt()).coerceIn(130, 255)
                quotePaint.alpha = pulseAlpha
                drawTextBlock("CONTINUING PLAYBACK", TextPaint(hintPaint), leftTextX, stageTop + 26f, textWidth, 1)
                drawTextBlock("Playing live from ${formatTimeMs(pausedPosMs)}", quotePaint, leftTextX, stageTop + 54f, textWidth, 2)
            }
            canvas.restore()

            // 3. Animated live timestamp & progress scrub bar
            val progFrac = if (totalFrames > 1) frameIdx.toFloat() / (totalFrames - 1).toFloat() else 0f
            val barY = 758f
            canvas.drawText("${formatTimeMs(songTimeMs)}  •  LIVE STORY", 36f, barY - 10f, timePaint)
            canvas.drawRoundRect(RectF(36f, barY, (width - 36).toFloat(), barY + 6f), 3f, 3f, progressBgPaint)
            val fillRight = 36f + (width - 72f) * progFrac.coerceIn(0f, 1f)
            canvas.drawRoundRect(RectF(36f, barY, fillRight, barY + 6f), 3f, 3f, progressFgPaint)
            canvas.drawCircle(fillRight.coerceIn(40f, (width - 40).toFloat()), barY + 3f, 6.5f, progressFgPaint)
        }

        val videoFormat = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, 2_600_000)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        val audioFormat = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, targetRate, 2).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, 128_000)
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
        }

        val videoCodec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        val audioCodec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        val muxer = MediaMuxer(outMp4Path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

        var inputSurface: Surface? = null
        var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
        var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
        var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
        var glProgram = 0
        var glTexId = 0

        var videoTrack = -1
        var audioTrack = -1
        var muxerStarted = false

        try {
            videoCodec.configure(videoFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            inputSurface = videoCodec.createInputSurface()
            audioCodec.configure(audioFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            videoCodec.start()
            audioCodec.start()

            // Set up EGL14 + GLES20 quad texture blitter on encoder InputSurface
            eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (eglDisplay == EGL14.EGL_NO_DISPLAY) throw RuntimeException("EGL14 eglGetDisplay failed")
            val version = IntArray(2)
            if (!EGL14.eglInitialize(eglDisplay, version, 0, version, 1)) throw RuntimeException("EGL14 eglInitialize failed")

            val configs = arrayOfNulls<EGLConfig>(1)
            val numConfigs = IntArray(1)
            val attribWithRecordable = intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                0x3142, 1, // EGL_RECORDABLE_ANDROID
                EGL14.EGL_NONE
            )
            if (!EGL14.eglChooseConfig(eglDisplay, attribWithRecordable, 0, configs, 0, 1, numConfigs, 0) || numConfigs[0] <= 0) {
                val fallbackAttrib = intArrayOf(
                    EGL14.EGL_RED_SIZE, 8,
                    EGL14.EGL_GREEN_SIZE, 8,
                    EGL14.EGL_BLUE_SIZE, 8,
                    EGL14.EGL_ALPHA_SIZE, 8,
                    EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                    EGL14.EGL_NONE
                )
                if (!EGL14.eglChooseConfig(eglDisplay, fallbackAttrib, 0, configs, 0, 1, numConfigs, 0) || numConfigs[0] <= 0) {
                    throw RuntimeException("EGL14 eglChooseConfig failed")
                }
            }
            eglContext = EGL14.eglCreateContext(
                eglDisplay,
                configs[0],
                EGL14.EGL_NO_CONTEXT,
                intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE),
                0
            )
            if (eglContext == EGL14.EGL_NO_CONTEXT) throw RuntimeException("EGL14 eglCreateContext failed")
            eglSurface = EGL14.eglCreateWindowSurface(
                eglDisplay,
                configs[0],
                inputSurface,
                intArrayOf(EGL14.EGL_NONE),
                0
            )
            if (eglSurface == EGL14.EGL_NO_SURFACE) throw RuntimeException("EGL14 eglCreateWindowSurface failed")
            if (!EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)) {
                throw RuntimeException("EGL14 eglMakeCurrent failed")
            }

            val vShader = compileGlShader(
                GLES20.GL_VERTEX_SHADER,
                """
                attribute vec4 aPosition;
                attribute vec2 aTexCoord;
                varying vec2 vTexCoord;
                void main() {
                    gl_Position = aPosition;
                    vTexCoord = aTexCoord;
                }
                """.trimIndent()
            )
            val fShader = compileGlShader(
                GLES20.GL_FRAGMENT_SHADER,
                """
                precision mediump float;
                varying vec2 vTexCoord;
                uniform sampler2D uTexture;
                void main() {
                    gl_FragColor = texture2D(uTexture, vTexCoord);
                }
                """.trimIndent()
            )
            glProgram = GLES20.glCreateProgram()
            GLES20.glAttachShader(glProgram, vShader)
            GLES20.glAttachShader(glProgram, fShader)
            GLES20.glLinkProgram(glProgram)
            GLES20.glDeleteShader(vShader)
            GLES20.glDeleteShader(fShader)

            val texIds = IntArray(1)
            GLES20.glGenTextures(1, texIds, 0)
            glTexId = texIds[0]
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, glTexId)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)

            val posData = floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)
            val texData = floatArrayOf(0f, 1f, 1f, 1f, 0f, 0f, 1f, 0f)
            val posBuf: FloatBuffer = ByteBuffer.allocateDirect(posData.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().put(posData).apply { position(0) }
            val texBuf: FloatBuffer = ByteBuffer.allocateDirect(texData.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().put(texData).apply { position(0) }

            val aPosLoc = GLES20.glGetAttribLocation(glProgram, "aPosition")
            val aTexLoc = GLES20.glGetAttribLocation(glProgram, "aTexCoord")
            val uTexLoc = GLES20.glGetUniformLocation(glProgram, "uTexture")

            val frameCount = ((totalDurationUs / frameDurationUs).toInt()).coerceIn(30, 225)
            var vInIdx = 0
            var vEosSent = false
            var vEosDone = false

            var aCursor = 0
            var aEosSent = false
            var aEosDone = false

            val vBufInfo = MediaCodec.BufferInfo()
            val aBufInfo = MediaCodec.BufferInfo()

            val pendingVideo = ArrayList<Pair<ByteArray, MediaCodec.BufferInfo>>()
            val pendingAudio = ArrayList<Pair<ByteArray, MediaCodec.BufferInfo>>()

            fun cloneInfo(src: MediaCodec.BufferInfo): MediaCodec.BufferInfo = MediaCodec.BufferInfo().apply {
                set(0, src.size, src.presentationTimeUs, src.flags)
            }

            fun flushPendingIfReady() {
                if (!muxerStarted && videoTrack != -1 && audioTrack != -1) {
                    muxer.start()
                    muxerStarted = true
                    for ((bytes, info) in pendingVideo) {
                        muxer.writeSampleData(videoTrack, ByteBuffer.wrap(bytes), info)
                    }
                    pendingVideo.clear()
                    for ((bytes, info) in pendingAudio) {
                        muxer.writeSampleData(audioTrack, ByteBuffer.wrap(bytes), info)
                    }
                    pendingAudio.clear()
                }
            }

            fun drainEncoders(timeoutUs: Long): Boolean {
                var progressed = false
                var drainV = true
                while (drainV && !vEosDone) {
                    val outIdx = videoCodec.dequeueOutputBuffer(vBufInfo, timeoutUs)
                    when {
                        outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            progressed = true
                            if (videoTrack == -1) {
                                videoTrack = muxer.addTrack(videoCodec.outputFormat)
                                flushPendingIfReady()
                            }
                        }
                        outIdx >= 0 -> {
                            progressed = true
                            val outBuf = videoCodec.getOutputBuffer(outIdx)
                            if (outBuf != null && vBufInfo.size > 0 && (vBufInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                                outBuf.position(vBufInfo.offset)
                                outBuf.limit(vBufInfo.offset + vBufInfo.size)
                                if (muxerStarted) {
                                    muxer.writeSampleData(videoTrack, outBuf, vBufInfo)
                                } else {
                                    val copy = ByteArray(vBufInfo.size)
                                    outBuf.get(copy)
                                    pendingVideo.add(Pair(copy, cloneInfo(vBufInfo)))
                                }
                            }
                            videoCodec.releaseOutputBuffer(outIdx, false)
                            if ((vBufInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                                vEosDone = true
                            }
                        }
                        else -> drainV = false
                    }
                }

                var drainA = true
                while (drainA && !aEosDone) {
                    val outIdx = audioCodec.dequeueOutputBuffer(aBufInfo, timeoutUs)
                    when {
                        outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            progressed = true
                            if (audioTrack == -1) {
                                audioTrack = muxer.addTrack(audioCodec.outputFormat)
                                flushPendingIfReady()
                            }
                        }
                        outIdx >= 0 -> {
                            progressed = true
                            val outBuf = audioCodec.getOutputBuffer(outIdx)
                            if (outBuf != null && aBufInfo.size > 0 && (aBufInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                                outBuf.position(aBufInfo.offset)
                                outBuf.limit(aBufInfo.offset + aBufInfo.size)
                                if (muxerStarted) {
                                    muxer.writeSampleData(audioTrack, outBuf, aBufInfo)
                                } else {
                                    val copy = ByteArray(aBufInfo.size)
                                    outBuf.get(copy)
                                    pendingAudio.add(Pair(copy, cloneInfo(aBufInfo)))
                                }
                            }
                            audioCodec.releaseOutputBuffer(outIdx, false)
                            if ((aBufInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                                aEosDone = true
                            }
                        }
                        else -> drainA = false
                    }
                }
                return progressed
            }

            var idleRounds = 0
            while ((!vEosDone || !aEosDone) && idleRounds < 600) {
                var didWork = false
                if (!vEosSent) {
                    if (vInIdx >= frameCount) {
                        videoCodec.signalEndOfInputStream()
                        vEosSent = true
                        didWork = true
                    } else {
                        renderFrameAt(vInIdx, frameCount)
                        val ptsUs = vInIdx * frameDurationUs
                        GLES20.glViewport(0, 0, width, height)
                        GLES20.glUseProgram(glProgram)
                        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
                        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, glTexId)
                        GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, workBmp, 0)
                        GLES20.glUniform1i(uTexLoc, 0)
                        GLES20.glEnableVertexAttribArray(aPosLoc)
                        GLES20.glVertexAttribPointer(aPosLoc, 2, GLES20.GL_FLOAT, false, 0, posBuf)
                        GLES20.glEnableVertexAttribArray(aTexLoc)
                        GLES20.glVertexAttribPointer(aTexLoc, 2, GLES20.GL_FLOAT, false, 0, texBuf)
                        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
                        EGLExt.eglPresentationTimeANDROID(eglDisplay, eglSurface, ptsUs * 1000L)
                        EGL14.eglSwapBuffers(eglDisplay, eglSurface)
                        vInIdx++
                        didWork = true
                    }
                }

                if (!aEosSent) {
                    var fed = 0
                    while (fed < 4 && !aEosSent) {
                        val idx = audioCodec.dequeueInputBuffer(2_000)
                        if (idx < 0) break
                        didWork = true
                        fed++
                        val inBuf = audioCodec.getInputBuffer(idx)
                        if (inBuf == null || aCursor >= totalPcmToEncode) {
                            val endPts = ((aCursor.toLong() * 1_000_000L) / bytesPerSec.toLong())
                            audioCodec.queueInputBuffer(idx, 0, 0, endPts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            aEosSent = true
                        } else {
                            inBuf.clear()
                            val chunkLen = minOf(inBuf.remaining(), totalPcmToEncode - aCursor)
                            inBuf.put(normalizedPcm, aCursor, chunkLen)
                            val ptsUs = ((aCursor.toLong() * 1_000_000L) / bytesPerSec.toLong())
                            audioCodec.queueInputBuffer(idx, 0, chunkLen, ptsUs, 0)
                            aCursor += chunkLen
                        }
                    }
                }

                if (drainEncoders(if (vEosSent && aEosSent) 5_000 else 1_000)) {
                    didWork = true
                }
                idleRounds = if (didWork) 0 else idleRounds + 1
            }

            val outFile = File(outMp4Path)
            val ok = muxerStarted && outFile.exists() && outFile.length() > 1024
            return Pair(ok, if (ok) null else "MP4 muxer produced empty file")
        } finally {
            try {
                if (glTexId != 0) GLES20.glDeleteTextures(1, intArrayOf(glTexId), 0)
                if (glProgram != 0) GLES20.glDeleteProgram(glProgram)
            } catch (_: Exception) {}
            try {
                if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
                    EGL14.eglMakeCurrent(eglDisplay, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                    if (eglSurface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(eglDisplay, eglSurface)
                    if (eglContext != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(eglDisplay, eglContext)
                    EGL14.eglReleaseThread()
                    EGL14.eglTerminate(eglDisplay)
                }
            } catch (_: Exception) {}
            try { inputSurface?.release() } catch (_: Exception) {}
            try { bgBmp.recycle() } catch (_: Exception) {}
            try { workBmp.recycle() } catch (_: Exception) {}
            try { videoCodec.stop() } catch (_: Exception) {}
            try { videoCodec.release() } catch (_: Exception) {}
            try { audioCodec.stop() } catch (_: Exception) {}
            try { audioCodec.release() } catch (_: Exception) {}
            if (muxerStarted) {
                try { muxer.stop() } catch (_: Exception) {}
            }
            try { muxer.release() } catch (_: Exception) {}
        }
    }

    private fun extractCertSha256Set(pkgInfo: android.content.pm.PackageInfo): Set<String> {
        val md = MessageDigest.getInstance("SHA-256")
        val sigs: Array<out android.content.pm.Signature> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = pkgInfo.signingInfo
            val fromSigningInfo = if (signingInfo != null) {
                if (signingInfo.hasMultipleSigners()) {
                    signingInfo.apkContentsSigners ?: emptyArray()
                } else {
                    val history = signingInfo.signingCertificateHistory
                    if (!history.isNullOrEmpty()) history else (signingInfo.apkContentsSigners ?: emptyArray())
                }
            } else {
                emptyArray()
            }
            if (fromSigningInfo.isNotEmpty()) {
                fromSigningInfo
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.signatures ?: emptyArray()
            }
        } else {
            @Suppress("DEPRECATION")
            pkgInfo.signatures ?: emptyArray()
        }
        return sigs.map { sig ->
            md.digest(sig.toByteArray()).joinToString("") { "%02x".format(it) }
        }.toSet()
    }

    private fun readPackageInfoWithSignatures(isArchive: Boolean, pathOrPkg: String): android.content.pm.PackageInfo? {
        val candidateFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            @Suppress("DEPRECATION")
            listOf(
                PackageManager.GET_SIGNING_CERTIFICATES,
                PackageManager.GET_SIGNATURES,
                PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES,
            )
        } else {
            @Suppress("DEPRECATION")
            listOf(PackageManager.GET_SIGNATURES)
        }
        var fallbackInfo: android.content.pm.PackageInfo? = null
        for (flags in candidateFlags) {
            val info = try {
                if (isArchive) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        packageManager.getPackageArchiveInfo(pathOrPkg, PackageManager.PackageInfoFlags.of(flags.toLong()))
                    } else {
                        @Suppress("DEPRECATION")
                        packageManager.getPackageArchiveInfo(pathOrPkg, flags)
                    }
                } else {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        packageManager.getPackageInfo(pathOrPkg, PackageManager.PackageInfoFlags.of(flags.toLong()))
                    } else {
                        @Suppress("DEPRECATION")
                        packageManager.getPackageInfo(pathOrPkg, flags)
                    }
                }
            } catch (_: Exception) {
                null
            }
            if (info != null) {
                if (fallbackInfo == null) fallbackInfo = info
                if (extractCertSha256Set(info).isNotEmpty()) {
                    return info
                }
            }
        }
        return fallbackInfo
    }

    private fun verifyApkSignatureAgainstInstalled(apkPath: String): Pair<Boolean, String?> {
        return try {
            val apkFile = File(apkPath)
            if (!apkFile.exists()) {
                return Pair(false, "Downloaded APK file does not exist.")
            }
            val installedInfo = readPackageInfoWithSignatures(isArchive = false, pathOrPkg = packageName)
                ?: return Pair(false, "Could not inspect installed app signing certificates.")
            val archiveInfo = readPackageInfoWithSignatures(isArchive = true, pathOrPkg = apkPath)
                ?: return Pair(false, "Downloaded APK appears corrupted or invalid.")
            if (archiveInfo.packageName != packageName) {
                return Pair(false, "APK package ID (${archiveInfo.packageName}) does not match $packageName.")
            }
            val installedCerts = extractCertSha256Set(installedInfo)
            val archiveCerts = extractCertSha256Set(archiveInfo)
            if (installedCerts.isEmpty() || archiveCerts.isEmpty()) {
                // Some Android TV 9-11 OEM ROMs fail to populate PackageInfo.signingInfo from
                // getPackageArchiveInfo even for valid APKs; PackageInstaller.Session will still
                // strictly enforce signature verification at install time.
                Log.w(TAG, "getPackageArchiveInfo returned empty certs (installed=${installedCerts.size}, archive=${archiveCerts.size}); deferring to Android PackageInstaller.")
                return Pair(true, null)
            }
            val matches = installedCerts.intersect(archiveCerts).isNotEmpty()
            if (!matches) {
                Pair(false, "This update APK is signed with a different key than the installed app and cannot be installed.")
            } else {
                Pair(true, null)
            }
        } catch (e: Exception) {
            Pair(false, "APK signature check failed: ${e.message}")
        }
    }

    private fun installApkViaPackageInstaller(apkPath: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            result.error("PERMISSION_DENIED", "Install unknown apps permission is not granted.", null)
            return
        }
        val sigCheck = verifyApkSignatureAgainstInstalled(apkPath)
        if (!sigCheck.first) {
            result.error("SIGNATURE_MISMATCH", sigCheck.second ?: "Signature mismatch", null)
            return
        }
        val apkFile = File(apkPath)
        Thread {
            var session: PackageInstaller.Session? = null
            try {
                val installer = packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
                    setAppPackageName(packageName)
                    setSize(apkFile.length())
                }
                val sessionId = installer.createSession(params)
                session = installer.openSession(sessionId)
                apkFile.inputStream().use { input ->
                    session.openWrite("argon_update.apk", 0, apkFile.length()).use { out ->
                        input.copyTo(out)
                        session.fsync(out)
                    }
                }
                val callbackIntent = Intent(this, UpdateInstallReceiver::class.java)
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pendingIntent = PendingIntent.getBroadcast(this, sessionId, callbackIntent, piFlags)
                session.commit(pendingIntent.intentSender)
                runOnUiThread { result.success("pending_user_confirmation") }
            } catch (e: Exception) {
                try { session?.abandon() } catch (_: Exception) {}
                runOnUiThread { result.error("INSTALL_ERROR", e.message ?: "PackageInstaller commit failed", null) }
            }
        }.start()
    }

    /**
     * Composes a crisp, native 1080x1920 (exact 9:16) Instagram Story JPEG (quality 98).
     * Because Android Instagram Stories applies power-of-2 BitmapFactory.inSampleSize=2
     * whenever an incoming image exceeds 1080x1920 (halving 1170x2600 down to blurry 585p),
     * rendering onto an exact 1080x1920 ARGB_8888 canvas with filtered downsampling guarantees
     * inSampleSize=1 pixel-for-pixel Full-HD sharpness in Instagram Stories.
     */
    private fun composeSharpInstagramStory1080p(
        srcFile: File,
        outFile: File,
        bgTopHex: String,
        bgBottomHex: String,
    ): Boolean {
        var srcBmp: Bitmap? = null
        var scaledBmp: Bitmap? = null
        var outBmp: Bitmap? = null
        try {
            val opts = BitmapFactory.Options().apply {
                inPreferredConfig = Bitmap.Config.ARGB_8888
                inScaled = false
            }
            srcBmp = BitmapFactory.decodeFile(srcFile.absolutePath, opts) ?: return false
            val srcW = srcBmp.width
            val srcH = srcBmp.height
            if (srcW <= 0 || srcH <= 0) return false

            val dstW = 1080
            val dstH = 1920
            outBmp = Bitmap.createBitmap(dstW, dstH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(outBmp)

            val topColor = try { Color.parseColor(bgTopHex) } catch (_: Exception) { Color.parseColor("#0A0A12") }
            val botColor = try { Color.parseColor(bgBottomHex) } catch (_: Exception) { Color.parseColor("#07070B") }
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply {
                shader = LinearGradient(
                    0f, 0f, 0f, dstH.toFloat(),
                    topColor, botColor,
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, dstW.toFloat(), dstH.toFloat(), bgPaint)

            val srcAspect = srcW.toFloat() / srcH.toFloat()
            val targetW: Int
            val targetH: Int
            if (srcAspect <= 0.68f) {
                // Portrait Rewind / 9:16..9:21 capture: fit cleanly inside 1080x1920 without cropping text
                val scale = minOf(dstW.toFloat() / srcW.toFloat(), dstH.toFloat() / srcH.toFloat())
                targetW = maxOf(1, Math.round(srcW * scale))
                targetH = maxOf(1, Math.round(srcH * scale))
            } else {
                // Square (1:1) or Post (4:5) Lyric Story Card: frame crisply with sleek side margins
                val maxCardW = 960f
                val maxCardH = 1640f
                val scale = minOf(maxCardW / srcW.toFloat(), maxCardH / srcH.toFloat())
                targetW = maxOf(1, Math.round(srcW * scale))
                targetH = maxOf(1, Math.round(srcH * scale))
            }

            // Filtered high-quality resize (step-halve once if shrinking > 2x for extra crispness)
            var current: Bitmap = srcBmp
            if (current.width > targetW * 2 && current.height > targetH * 2) {
                val mid = Bitmap.createScaledBitmap(current, targetW * 2, targetH * 2, true)
                if (mid != current) {
                    current.recycle()
                    srcBmp = null
                    current = mid
                }
            }
            scaledBmp = Bitmap.createScaledBitmap(current, targetW, targetH, true)
            if (scaledBmp != current) {
                current.recycle()
                srcBmp = null
            }

            val left = (dstW - targetW) / 2f
            val top = (dstH - targetH) / 2f
            val bmpPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
            canvas.drawBitmap(scaledBmp, left, top, bmpPaint)

            outFile.outputStream().use { fos ->
                outBmp.compress(Bitmap.CompressFormat.JPEG, 98, fos)
                fos.flush()
            }
            return outFile.exists() && outFile.length() > 0L
        } catch (e: Exception) {
            Log.w(TAG, "composeSharpInstagramStory1080p fallback: ${e.message}")
            return false
        } finally {
            try { srcBmp?.recycle() } catch (_: Exception) {}
            try { scaledBmp?.recycle() } catch (_: Exception) {}
            try { outBmp?.recycle() } catch (_: Exception) {}
        }
    }
}
