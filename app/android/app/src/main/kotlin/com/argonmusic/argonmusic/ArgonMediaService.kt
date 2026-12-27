package com.argonmusic.argonmusic

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.view.KeyEvent
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Robust Foreground Audio Service for ArgonMusic managing:
 * - Real Android MediaSession with accurate duration, position, and metadata
 * - Media transport controls (play, pause, next, prev, seek bar) on Lock Screen and Quick Settings
 * - Headset and Bluetooth media buttons (AirPods, car stereos, AVRCP) with multi-tap detection
 * - Audio focus management and "becoming noisy" (unplug / BT disconnect) pause handling
 * - Low-latency audio and Wi-Fi locks to eliminate playback jitter and buffer underruns
 */
class ArgonMediaService : Service() {

    interface ServiceCallbackListener {
        fun onPlay()
        fun onPause()
        fun onNext()
        fun onPrevious()
        fun onSeekTo(positionMs: Long)
        fun onMediaButtonEvent(event: String)
    }

    companion object {
        private const val TAG = "ArgonMediaService"
        const val CHANNEL_ID = "argon_playback_channel"
        const val NOTIFICATION_ID = 40401

        const val ACTION_START = "com.argonmusic.action.START"
        const val ACTION_UPDATE_METADATA = "com.argonmusic.action.UPDATE_METADATA"
        const val ACTION_UPDATE_PLAYBACK = "com.argonmusic.action.UPDATE_PLAYBACK"
        const val ACTION_PLAY = "com.argonmusic.action.PLAY"
        const val ACTION_PAUSE = "com.argonmusic.action.PAUSE"
        const val ACTION_TOGGLE_PLAY_PAUSE = "com.argonmusic.action.TOGGLE_PLAY_PAUSE"
        const val ACTION_NEXT = "com.argonmusic.action.NEXT"
        const val ACTION_PREV = "com.argonmusic.action.PREV"
        const val ACTION_STOP = "com.argonmusic.action.STOP"
        const val ACTION_SEEK_TO = "com.argonmusic.action.SEEK_TO"

        var callbackListener: ServiceCallbackListener? = null
        var activeInstance: ArgonMediaService? = null
        var themeAccentColor: Int? = null
        var themeSurfaceColor: Int? = null

        fun updateThemeColors(accentColor: Int?, surfaceColor: Int?) {
            themeAccentColor = accentColor
            themeSurfaceColor = surfaceColor
            val instance = activeInstance
            if (instance != null) {
                instance.mainHandler.post {
                    instance.showOrUpdateNotification()
                }
            }
        }

        init {
            try {
                System.loadLibrary("c++_shared")
            } catch (e: Throwable) {
                Log.w(TAG, "c++_shared: ${e.message}")
            }
            try {
                System.loadLibrary("rust_core")
            } catch (e: Throwable) {
                Log.e(TAG, "Failed to load rust_core in service: ${e.message}")
            }
        }

        fun updateMetadata(
            context: Context,
            title: String,
            artist: String,
            album: String,
            durationMs: Long,
            coverUrl: String?
        ) {
            val instance = activeInstance
            if (instance != null) {
                instance.mainHandler.post {
                    instance.applyMetadataInternal(title, artist, album, durationMs, coverUrl)
                }
                return
            }
            val intent = Intent(context, ArgonMediaService::class.java).apply {
                action = ACTION_UPDATE_METADATA
                putExtra("title", title)
                putExtra("artist", artist)
                putExtra("album", album)
                putExtra("durationMs", durationMs)
                putExtra("coverUrl", coverUrl)
            }
            safeStart(context, intent)
        }

        fun updatePlayback(
            context: Context,
            isPlaying: Boolean,
            positionMs: Long,
            durationMs: Long? = null
        ) {
            val instance = activeInstance
            if (instance != null) {
                instance.mainHandler.post {
                    instance.applyPlaybackInternal(isPlaying, positionMs, durationMs)
                }
                return
            }
            val intent = Intent(context, ArgonMediaService::class.java).apply {
                action = ACTION_UPDATE_PLAYBACK
                putExtra("isPlaying", isPlaying)
                putExtra("positionMs", positionMs)
                if (durationMs != null && durationMs > 0) {
                    putExtra("durationMs", durationMs)
                }
            }
            safeStart(context, intent)
        }

        fun stopService(context: Context) {
            val instance = activeInstance
            if (instance != null) {
                instance.mainHandler.post {
                    instance.handleStop()
                }
                return
            }
            try {
                context.stopService(Intent(context, ArgonMediaService::class.java))
            } catch (e: Exception) {
                Log.w(TAG, "stopService: ${e.message}")
            }
        }

        internal fun safeStart(context: Context, intent: Intent) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (e: Exception) {
                Log.w(TAG, "safeStart failed: ${e.message}")
            }
        }
    }

    private external fun nativeStopPlayback()
    private external fun nativeResumePlayback()
    private external fun nativePausePlayback()

    private var isForegroundServiceStarted = false

    private var mediaSession: MediaSession? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var audioManager: AudioManager? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    @Volatile
    private var hasAudioFocus: Boolean = false

    private var currentTitle: String = "ArgonMusic"
    private var currentArtist: String = "Hi-Res Audio Player"
    private var currentAlbum: String = ""
    private var currentDurationMs: Long = 0L
    private var currentPositionMs: Long = 0L
    private var currentCoverUrl: String? = null
    private var currentArtBitmap: Bitmap? = null
    var isPlaying: Boolean = false
        private set

    internal fun getCurrentArtworkBitmap(): Bitmap? = currentArtBitmap

    // Multi-tap detector for wired headsets and AirPods single-button hook (350ms window)
    private var headsetHookTapCount = 0
    internal val mainHandler = Handler(Looper.getMainLooper())
    private val imageExecutor = Executors.newSingleThreadExecutor()

    private val headsetHookRunnable = Runnable {
        val taps = headsetHookTapCount
        headsetHookTapCount = 0
        Log.i(TAG, "Headset multi-tap resolved: $taps tap(s)")
        notifyMediaButtonEvent("HEADSETHOOK_$taps")
        when (taps) {
            1 -> handleTogglePlayPause()
            2 -> handleNext()
            3 -> handlePrevious()
            else -> if (taps > 3) handlePrevious()
        }
    }

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (AudioManager.ACTION_AUDIO_BECOMING_NOISY == intent?.action) {
                Log.i(TAG, "Audio becoming noisy: headphones unplugged or Bluetooth disconnected. Pausing.")
                notifyMediaButtonEvent("AUDIO_BECOMING_NOISY")
                handlePause()
            }
        }
    }
    private var isNoisyReceiverRegistered = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        activeInstance = this
        audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        initWakeAndWifiLocks()
        initMediaSession()
        createNotificationChannel()
        registerNoisyReceiver()
        showOrUpdateNotification()
    }

    private fun initWakeAndWifiLocks() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "argonmusic:playback_wakelock")
            wakeLock?.setReferenceCounted(false)
        } catch (e: Exception) {
            Log.w(TAG, "initWakeLock: ${e.message}")
        }

        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                wifiLock = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_LOW_LATENCY, "argonmusic:playback_wifilock")
            } else {
                @Suppress("DEPRECATION")
                wifiLock = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "argonmusic:playback_wifilock")
            }
            wifiLock?.setReferenceCounted(false)
        } catch (e: Exception) {
            Log.w(TAG, "initWifiLock: ${e.message}")
        }
    }

    private fun registerNoisyReceiver() {
        if (!isNoisyReceiverRegistered) {
            try {
                registerReceiver(noisyReceiver, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
                isNoisyReceiverRegistered = true
            } catch (e: Exception) {
                Log.w(TAG, "registerNoisyReceiver: ${e.message}")
            }
        }
    }

    private fun unregisterNoisyReceiver() {
        if (isNoisyReceiverRegistered) {
            try {
                unregisterReceiver(noisyReceiver)
                isNoisyReceiverRegistered = false
            } catch (e: Exception) {
                Log.w(TAG, "unregisterNoisyReceiver: ${e.message}")
            }
        }
    }

    private fun initMediaSession() {
        try {
            mediaSession = MediaSession(this, "ArgonMediaSession").apply {
                @Suppress("DEPRECATION")
                setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)

                val mbIntent = Intent(Intent.ACTION_MEDIA_BUTTON, null, this@ArgonMediaService, MediaButtonReceiver::class.java)
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val mbPendingIntent = PendingIntent.getBroadcast(
                    this@ArgonMediaService,
                    0,
                    mbIntent,
                    flags
                )
                setMediaButtonReceiver(mbPendingIntent)

                setCallback(object : MediaSession.Callback() {
                    override fun onPlay() {
                        super.onPlay()
                        Log.i(TAG, "MediaSession.Callback: onPlay()")
                        notifyMediaButtonEvent("ON_PLAY")
                        handlePlay()
                    }

                    override fun onPause() {
                        super.onPause()
                        Log.i(TAG, "MediaSession.Callback: onPause()")
                        notifyMediaButtonEvent("ON_PAUSE")
                        handlePause()
                    }

                    override fun onSkipToNext() {
                        super.onSkipToNext()
                        Log.i(TAG, "MediaSession.Callback: onSkipToNext()")
                        notifyMediaButtonEvent("ON_SKIP_TO_NEXT")
                        handleNext()
                    }

                    override fun onSkipToPrevious() {
                        super.onSkipToPrevious()
                        Log.i(TAG, "MediaSession.Callback: onSkipToPrevious()")
                        notifyMediaButtonEvent("ON_SKIP_TO_PREVIOUS")
                        handlePrevious()
                    }

                    override fun onSeekTo(pos: Long) {
                        super.onSeekTo(pos)
                        Log.i(TAG, "MediaSession.Callback: onSeekTo($pos)")
                        notifyMediaButtonEvent("ON_SEEK_TO_$pos")
                        handleSeekTo(pos)
                    }

                    override fun onFastForward() {
                        super.onFastForward()
                        val newPos = currentPositionMs + 10000L
                        Log.i(TAG, "MediaSession.Callback: onFastForward() -> $newPos")
                        notifyMediaButtonEvent("ON_FAST_FORWARD")
                        handleSeekTo(newPos)
                    }

                    override fun onRewind() {
                        super.onRewind()
                        val newPos = maxOf(0L, currentPositionMs - 10000L)
                        Log.i(TAG, "MediaSession.Callback: onRewind() -> $newPos")
                        notifyMediaButtonEvent("ON_REWIND")
                        handleSeekTo(newPos)
                    }

                    override fun onStop() {
                        super.onStop()
                        Log.i(TAG, "MediaSession.Callback: onStop()")
                        notifyMediaButtonEvent("ON_STOP")
                        handleStop()
                    }

                    override fun onMediaButtonEvent(mediaButtonIntent: Intent): Boolean {
                        val ke = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                        } else {
                            @Suppress("DEPRECATION")
                            mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                        } ?: return super.onMediaButtonEvent(mediaButtonIntent)

                        val code = ke.keyCode
                        val isKnownMediaKey = code == KeyEvent.KEYCODE_HEADSETHOOK ||
                            code == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE ||
                            code == KeyEvent.KEYCODE_MEDIA_PLAY ||
                            code == KeyEvent.KEYCODE_MEDIA_PAUSE ||
                            code == KeyEvent.KEYCODE_MEDIA_NEXT ||
                            code == KeyEvent.KEYCODE_MEDIA_PREVIOUS ||
                            code == KeyEvent.KEYCODE_MEDIA_STOP ||
                            code == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD ||
                            code == KeyEvent.KEYCODE_MEDIA_REWIND

                        // Consume ACTION_UP too so Android does NOT double-dispatch through super.onMediaButtonEvent().
                        if (ke.action == KeyEvent.ACTION_UP && isKnownMediaKey) {
                            return true
                        }
                        if (ke.action == KeyEvent.ACTION_DOWN) {
                            if (ke.repeatCount > 0 && isKnownMediaKey) return true
                            Log.i(TAG, "onMediaButtonEvent: keyCode=${ke.keyCode}, isPlaying=$isPlaying, source=${ke.source}")
                            when (code) {
                                KeyEvent.KEYCODE_HEADSETHOOK -> {
                                    onHeadsetHookPressed()
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_PLAY -> {
                                    notifyMediaButtonEvent("KEYCODE_MEDIA_PLAY")
                                    handlePlay()
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                                    notifyMediaButtonEvent("KEYCODE_MEDIA_PAUSE")
                                    // TWS buds (e.g. Realme Buds double-tap) may emit MEDIA_PAUSE even when already paused; resume cleanly.
                                    if (isPlaying) {
                                        handlePause()
                                    } else {
                                        handlePlay()
                                    }
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> {
                                    notifyMediaButtonEvent("KEYCODE_MEDIA_PLAY_PAUSE")
                                    handleTogglePlayPause()
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_NEXT -> {
                                    notifyMediaButtonEvent("KEYCODE_MEDIA_NEXT")
                                    handleNext()
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                                    notifyMediaButtonEvent("KEYCODE_MEDIA_PREVIOUS")
                                    handlePrevious()
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_STOP -> {
                                    notifyMediaButtonEvent("KEYCODE_MEDIA_STOP")
                                    handleStop()
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> {
                                    notifyMediaButtonEvent("KEYCODE_MEDIA_FAST_FORWARD")
                                    handleSeekTo(currentPositionMs + 10000L)
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_REWIND -> {
                                    notifyMediaButtonEvent("KEYCODE_MEDIA_REWIND")
                                    handleSeekTo(maxOf(0L, currentPositionMs - 10000L))
                                    return true
                                }
                            }
                        }
                        return super.onMediaButtonEvent(mediaButtonIntent)
                    }
                })

                updateSessionPlaybackState(false, 0L)
                isActive = true
            }
        } catch (e: Exception) {
            Log.w(TAG, "initMediaSession: ${e.message}")
        }
    }

    fun handleHeadsetHookFromReceiver() {
        onHeadsetHookPressed()
    }

    fun handleFastForward() {
        handleSeekTo(currentPositionMs + 10000L)
    }

    fun handleRewind() {
        handleSeekTo(maxOf(0L, currentPositionMs - 10000L))
    }

    private fun onHeadsetHookPressed() {
        headsetHookTapCount++
        mainHandler.removeCallbacks(headsetHookRunnable)
        mainHandler.postDelayed(headsetHookRunnable, 360L)
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "ArgonMusic Playback",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Foreground playback service for ArgonMusic"
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == null) {
            if (!isForegroundServiceStarted) {
                showOrUpdateNotification()
            }
            return START_NOT_STICKY
        }

        when (action) {
            Intent.ACTION_MEDIA_BUTTON -> {
                val ke = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                }
                if (ke != null && ke.action == KeyEvent.ACTION_DOWN) {
                    Log.i(TAG, "onStartCommand ACTION_MEDIA_BUTTON: ${ke.keyCode}")
                    when (ke.keyCode) {
                        KeyEvent.KEYCODE_HEADSETHOOK -> onHeadsetHookPressed()
                        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> handleTogglePlayPause()
                        KeyEvent.KEYCODE_MEDIA_PLAY -> handlePlay()
                        KeyEvent.KEYCODE_MEDIA_PAUSE -> if (isPlaying) handlePause() else handlePlay()
                        KeyEvent.KEYCODE_MEDIA_NEXT -> handleNext()
                        KeyEvent.KEYCODE_MEDIA_PREVIOUS -> handlePrevious()
                        KeyEvent.KEYCODE_MEDIA_STOP -> handleStop()
                        KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> handleSeekTo(currentPositionMs + 10000L)
                        KeyEvent.KEYCODE_MEDIA_REWIND -> handleSeekTo(maxOf(0L, currentPositionMs - 10000L))
                    }
                }
            }
            ACTION_UPDATE_METADATA -> {
                val title = intent.getStringExtra("title") ?: currentTitle
                val artist = intent.getStringExtra("artist") ?: currentArtist
                val album = intent.getStringExtra("album") ?: currentAlbum
                val durationMs = intent.getLongExtra("durationMs", currentDurationMs)
                val coverUrl = intent.getStringExtra("coverUrl")
                applyMetadataInternal(title, artist, album, durationMs, coverUrl)
            }
            ACTION_UPDATE_PLAYBACK -> {
                val playing = intent.getBooleanExtra("isPlaying", isPlaying)
                val pos = intent.getLongExtra("positionMs", currentPositionMs)
                val durationMs = if (intent.hasExtra("durationMs")) intent.getLongExtra("durationMs", currentDurationMs) else null
                applyPlaybackInternal(playing, pos, durationMs)
            }
            ACTION_TOGGLE_PLAY_PAUSE -> handleTogglePlayPause()
            ACTION_PLAY -> handlePlay()
            ACTION_PAUSE -> handlePause()
            ACTION_NEXT -> handleNext()
            ACTION_PREV -> handlePrevious()
            ACTION_SEEK_TO -> {
                val pos = intent.getLongExtra("positionMs", currentPositionMs)
                handleSeekTo(pos)
            }
            ACTION_STOP -> {
                handleStop()
                return START_NOT_STICKY
            }
        }

        return START_NOT_STICKY
    }

    fun applyMetadataInternal(
        title: String,
        artist: String,
        album: String,
        durationMs: Long,
        coverUrl: String?
    ) {
        val isNewTrack = (title != currentTitle || artist != currentArtist || coverUrl != currentCoverUrl)
        currentTitle = title
        currentArtist = artist
        currentAlbum = album
        if (durationMs > 0 || isNewTrack) {
            currentDurationMs = durationMs
        }

        if (isNewTrack) {
            currentArtBitmap = null // Immediate clear eliminates wrong artwork flash
            currentCoverUrl = coverUrl
            applyMetadataAndRefreshNotification()
            loadAlbumArtworkAsync(coverUrl)
        } else {
            applyMetadataAndRefreshNotification()
        }
    }

    fun applyPlaybackInternal(playing: Boolean, posMs: Long, durationMs: Long? = null) {
        val playStateChanged = (isPlaying != playing)
        isPlaying = playing
        currentPositionMs = posMs

        var durationUpdated = false
        if (durationMs != null && durationMs > 0 && durationMs != currentDurationMs) {
            currentDurationMs = durationMs
            durationUpdated = true
        }

        if (playing) {
            acquireLocks()
            requestAudioFocus()
            val sid = AndroidAudioBridge.activeAudioSessionId
            if (sid > 0) {
                AndroidAudioBridge.broadcastAudioEffectSession(applicationContext, sid, true)
            }
        } else {
            releaseLocks()
        }

        if (durationUpdated) {
            applyMetadataAndRefreshNotification()
        } else {
            updateSessionPlaybackState(playing, posMs)
            if (playStateChanged || !isForegroundServiceStarted) {
                showOrUpdateNotification()
            }
        }
    }

    private fun decodeBoundedBitmap(bytes: ByteArray, maxDim: Int = 512): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sampleSize = 1
        while ((bounds.outWidth / sampleSize) > maxDim * 2 || (bounds.outHeight / sampleSize) > maxDim * 2) {
            sampleSize *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
        if (decoded.width > maxDim || decoded.height > maxDim) {
            val scaled = Bitmap.createScaledBitmap(decoded, maxDim, maxDim, true)
            if (scaled !== decoded && !decoded.isRecycled) {
                decoded.recycle()
            }
            return scaled
        }
        return decoded
    }

    private fun decodeBoundedFileBitmap(path: String, maxDim: Int = 512): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sampleSize = 1
        while ((bounds.outWidth / sampleSize) > maxDim * 2 || (bounds.outHeight / sampleSize) > maxDim * 2) {
            sampleSize *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val decoded = BitmapFactory.decodeFile(path, opts) ?: return null
        if (decoded.width > maxDim || decoded.height > maxDim) {
            val scaled = Bitmap.createScaledBitmap(decoded, maxDim, maxDim, true)
            if (scaled !== decoded && !decoded.isRecycled) {
                decoded.recycle()
            }
            return scaled
        }
        return decoded
    }

    private fun loadAlbumArtworkAsync(urlStr: String?) {
        if (urlStr.isNullOrEmpty()) {
            currentArtBitmap = null
            applyMetadataAndRefreshNotification()
            return
        }

        imageExecutor.execute {
            try {
                var bmp: Bitmap? = null
                if (urlStr.startsWith("http://") || urlStr.startsWith("https://")) {
                    val url = URL(urlStr)
                    val conn = (url.openConnection() as HttpURLConnection).apply {
                        connectTimeout = 5000
                        readTimeout = 5000
                        doInput = true
                    }
                    conn.connect()
                    val bytes = conn.inputStream.use { input ->
                        val baos = java.io.ByteArrayOutputStream()
                        val buf = ByteArray(16384)
                        var total = 0
                        var n: Int
                        while (input.read(buf).also { n = it } != -1) {
                            total += n
                            if (total > 8 * 1024 * 1024) break
                            baos.write(buf, 0, n)
                        }
                        baos.toByteArray()
                    }
                    conn.disconnect()
                    if (bytes.isNotEmpty()) {
                        bmp = decodeBoundedBitmap(bytes, 512)
                    }
                } else {
                    val file = File(urlStr.replace("file://", ""))
                    if (file.exists()) {
                        bmp = decodeBoundedFileBitmap(file.absolutePath, 512)
                    }
                }

                mainHandler.post {
                    if (urlStr != currentCoverUrl) {
                        if (bmp != null && !bmp.isRecycled) bmp.recycle()
                        return@post
                    }
                    currentArtBitmap = bmp
                    applyMetadataAndRefreshNotification()
                }
            } catch (e: Throwable) {
                Log.w(TAG, "Failed loading album art: ${e.message}")
                mainHandler.post {
                    if (urlStr == currentCoverUrl) {
                        applyMetadataAndRefreshNotification()
                    }
                }
            }
        }
    }

    private fun applyMetadataAndRefreshNotification() {
        try {
            val metaBuilder = MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, currentArtist)
                .putString(MediaMetadata.METADATA_KEY_ALBUM, currentAlbum)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE, currentTitle)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, currentArtist)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION, currentAlbum)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, currentDurationMs)

            val safeArt = currentArtBitmap?.takeIf { !it.isRecycled }
            if (safeArt != null) {
                metaBuilder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, safeArt)
                metaBuilder.putBitmap(MediaMetadata.METADATA_KEY_ART, safeArt)
                metaBuilder.putBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON, safeArt)
            }

            mediaSession?.setMetadata(metaBuilder.build())
            updateSessionPlaybackState(isPlaying, currentPositionMs)
            showOrUpdateNotification()
        } catch (e: Exception) {
            Log.w(TAG, "applyMetadata: ${e.message}")
        }
    }

    private fun updateSessionPlaybackState(playing: Boolean, posMs: Long) {
        try {
            val state = if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
            val speed = if (playing) 1.0f else 0.0f
            val actions = PlaybackState.ACTION_PLAY or
                    PlaybackState.ACTION_PAUSE or
                    PlaybackState.ACTION_PLAY_PAUSE or
                    PlaybackState.ACTION_STOP or
                    PlaybackState.ACTION_SKIP_TO_NEXT or
                    PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                    PlaybackState.ACTION_SEEK_TO or
                    PlaybackState.ACTION_FAST_FORWARD or
                    PlaybackState.ACTION_REWIND

            val stateBuilder = PlaybackState.Builder()
                .setActions(actions)
                .setState(state, posMs, speed, SystemClock.elapsedRealtime())
                .setBufferedPosition(if (currentDurationMs > 0) currentDurationMs else posMs)

            mediaSession?.setPlaybackState(stateBuilder.build())
            mediaSession?.isActive = true
        } catch (e: Exception) {
            Log.w(TAG, "updateSessionPlaybackState: ${e.message}")
        }
    }

    private fun buildMinimalFallbackNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder.setContentTitle(currentTitle)
            .setContentText(currentArtist)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }

    private fun showOrUpdateNotification() {
        val notification = try {
            buildNotification(currentTitle, currentArtist, isPlaying)
        } catch (e: Throwable) {
            Log.w(TAG, "buildNotification fallback note: ${e.message}")
            buildMinimalFallbackNotification()
        }
        try {
            val safeArt = currentArtBitmap?.takeIf { !it.isRecycled }
            ArgonWidgetProvider.updateStateAndWidgets(
                applicationContext,
                currentTitle,
                currentArtist,
                isPlaying,
                safeArt
            )
        } catch (e: Throwable) {
            Log.w(TAG, "Widget sync note: ${e.message}")
        }
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            if (!isForegroundServiceStarted) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(
                        NOTIFICATION_ID,
                        notification,
                        android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                    )
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
                isForegroundServiceStarted = true
            } else {
                nm?.notify(NOTIFICATION_ID, notification)
            }
        } catch (e: Throwable) {
            Log.w(TAG, "showOrUpdateNotification error: ${e.message}")
        }
    }

    private fun buildNotification(title: String, artist: String, playing: Boolean): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        // Action 0: Previous
        val prevIntent = Intent(this, MediaActionReceiver::class.java).apply { action = ACTION_PREV }
        val prevPI = PendingIntent.getBroadcast(this, 101, prevIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val prevAction = Notification.Action.Builder(
            android.R.drawable.ic_media_previous, "Previous", prevPI
        ).build()

        // Action 1: Play/Pause Toggle
        val playPauseIntent = Intent(this, MediaActionReceiver::class.java).apply { action = ACTION_TOGGLE_PLAY_PAUSE }
        val playPausePI = PendingIntent.getBroadcast(this, 102, playPauseIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val playPauseIcon = if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val playPauseAction = Notification.Action.Builder(
            playPauseIcon, if (playing) "Pause" else "Play", playPausePI
        ).build()

        // Action 2: Next
        val nextIntent = Intent(this, MediaActionReceiver::class.java).apply { action = ACTION_NEXT }
        val nextPI = PendingIntent.getBroadcast(this, 103, nextIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val nextAction = Notification.Action.Builder(
            android.R.drawable.ic_media_next, "Next", nextPI
        ).build()

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        builder.setContentTitle(title)
            .setContentText(artist)
            .setSubText(if (currentAlbum.isNotBlank()) currentAlbum else null)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(contentPendingIntent)
            .setOngoing(true) // Always ongoing while service active so notification NEVER disappears when paused
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(prevAction)
            .addAction(playPauseAction)
            .addAction(nextAction)

        val safeArt = currentArtBitmap?.takeIf { !it.isRecycled }
        if (safeArt != null) {
            builder.setLargeIcon(safeArt)
        }

        val notifColor = themeSurfaceColor ?: themeAccentColor
        if (notifColor != null) {
            builder.setColor(notifColor)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                builder.setColorized(true)
            }
        }

        if (mediaSession != null) {
            val mediaStyle = Notification.MediaStyle()
                .setMediaSession(mediaSession?.sessionToken)
                .setShowActionsInCompactView(0, 1, 2)
            builder.setStyle(mediaStyle)
        }

        // Smart Island / Dynamic Island & Android 15+ Live Capsule metadata hints
        val islandExtras = android.os.Bundle().apply {
            putBoolean("android.extra.IS_LIVE_UPDATE", isPlaying)
            putBoolean("miui.showAction", true)
            putString("android.shortCriticalText", if (isPlaying) title.take(18) else "Paused")
            putBoolean("oplus.live_activity.enable", isPlaying)
        }
        builder.addExtras(islandExtras)

        return builder.build()
    }

    fun handlePlay() {
        isPlaying = true
        acquireLocks()
        requestAudioFocus()
        try {
            nativeResumePlayback()
        } catch (e: Throwable) {
            Log.w(TAG, "nativeResumePlayback: ${e.message}")
        }
        updateSessionPlaybackState(true, currentPositionMs)
        showOrUpdateNotification()
        callbackListener?.onPlay()
    }

    fun handlePause() {
        isPlaying = false
        releaseLocks()
        try {
            nativePausePlayback()
        } catch (e: Throwable) {
            Log.w(TAG, "nativePausePlayback: ${e.message}")
        }
        updateSessionPlaybackState(false, currentPositionMs)
        showOrUpdateNotification()
        callbackListener?.onPause()
    }

    fun handleTogglePlayPause() {
        if (isPlaying) handlePause() else handlePlay()
    }

    fun handleNext() {
        callbackListener?.onNext()
    }

    fun handlePrevious() {
        callbackListener?.onPrevious()
    }

    fun handleSeekTo(pos: Long) {
        currentPositionMs = pos
        updateSessionPlaybackState(isPlaying, pos)
        callbackListener?.onSeekTo(pos)
    }

    internal fun handleStop() {
        isPlaying = false
        isForegroundServiceStarted = false
        stopPlaybackAndReleaseAll()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun notifyMediaButtonEvent(event: String) {
        mainHandler.post {
            callbackListener?.onMediaButtonEvent(event)
        }
    }

    private fun acquireLocks() {
        try {
            if (wakeLock?.isHeld != true) {
                wakeLock?.acquire(3 * 60 * 60 * 1000L) // 3h timeout safety
            }
        } catch (e: Exception) {
            Log.w(TAG, "acquireWakeLock: ${e.message}")
        }
        try {
            if (wifiLock?.isHeld != true) {
                wifiLock?.acquire()
            }
        } catch (e: Exception) {
            Log.w(TAG, "acquireWifiLock: ${e.message}")
        }
    }

    private fun releaseLocks() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (e: Exception) {
            Log.w(TAG, "releaseWakeLock: ${e.message}")
        }
        try {
            if (wifiLock?.isHeld == true) {
                wifiLock?.release()
            }
        } catch (e: Exception) {
            Log.w(TAG, "releaseWifiLock: ${e.message}")
        }
    }

    private fun requestAudioFocus() {
        if (hasAudioFocus) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                if (audioFocusRequest == null) {
                    val attrs = AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                    audioFocusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                        .setAudioAttributes(attrs)
                        .setOnAudioFocusChangeListener { focusChange ->
                            when (focusChange) {
                                AudioManager.AUDIOFOCUS_LOSS,
                                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                                    hasAudioFocus = false
                                    handlePause()
                                }
                                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                                    // Slight ducking
                                }
                                AudioManager.AUDIOFOCUS_GAIN -> {
                                    hasAudioFocus = true
                                    if (!isPlaying) handlePlay()
                                }
                            }
                        }
                        .build()
                }
                val res = audioManager?.requestAudioFocus(audioFocusRequest!!)
                hasAudioFocus = (res == AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
            } else {
                @Suppress("DEPRECATION")
                val res = audioManager?.requestAudioFocus(
                    { focusChange ->
                        if (focusChange == AudioManager.AUDIOFOCUS_LOSS ||
                            focusChange == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) {
                            hasAudioFocus = false
                            handlePause()
                        } else if (focusChange == AudioManager.AUDIOFOCUS_GAIN) {
                            hasAudioFocus = true
                            if (!isPlaying) handlePlay()
                        }
                    },
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN
                )
                hasAudioFocus = (res == AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
            }
        } catch (e: Exception) {
            Log.w(TAG, "requestAudioFocus: ${e.message}")
        }
    }

    private fun abandonAudioFocus() {
        hasAudioFocus = false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && audioFocusRequest != null) {
                audioManager?.abandonAudioFocusRequest(audioFocusRequest!!)
            } else {
                @Suppress("DEPRECATION")
                audioManager?.abandonAudioFocus(null)
            }
        } catch (e: Exception) {
            Log.w(TAG, "abandonAudioFocus: ${e.message}")
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.i(TAG, "onTaskRemoved triggered: app swiped away from recents")
        var stopOnClose = true
        try {
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            if (prefs.contains("flutter.stopMusicOnCloseRecents")) {
                stopOnClose = prefs.getBoolean("flutter.stopMusicOnCloseRecents", true)
            } else {
                val settingsFile = File(filesDir, "settings.json")
                if (settingsFile.exists()) {
                    val content = settingsFile.readText()
                    if (content.contains("\"stopMusicOnCloseRecents\": false") ||
                        content.contains("\"stopMusicOnAppClose\": false")) {
                        stopOnClose = false
                    }
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed reading stopMusic preference, defaulting to true: ${e.message}")
        }

        if (stopOnClose) {
            Log.i(TAG, "stopMusicOnCloseRecents is ON. Stopping playback, releasing service & exiting process")
            stopPlaybackAndReleaseAll()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            android.os.Process.killProcess(android.os.Process.myPid())
        } else {
            Log.i(TAG, "stopMusicOnCloseRecents is OFF. Playback continues in background service")
        }
        super.onTaskRemoved(rootIntent)
    }

    fun stopPlaybackAndReleaseAll() {
        isForegroundServiceStarted = false
        try {
            nativeStopPlayback()
        } catch (e: Throwable) {
            Log.w(TAG, "nativeStopPlayback note: ${e.message}")
        }
        releaseLocks()
        abandonAudioFocus()
        unregisterNoisyReceiver()
        try {
            mediaSession?.isActive = false
            mediaSession?.release()
            mediaSession = null
        } catch (e: Throwable) {}
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(NOTIFICATION_ID)
        } catch (e: Throwable) {}
    }

    override fun onDestroy() {
        activeInstance = null
        stopPlaybackAndReleaseAll()
        imageExecutor.shutdown()
        super.onDestroy()
    }
}
