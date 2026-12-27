package com.argonmusic.argonmusic

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.widget.RemoteViews

/**
 * Shared widget updater and standard 4x1 Bar Home Widget for ArgonMusic.
 */
open class ArgonWidgetProvider : AppWidgetProvider() {

    open val layoutResId: Int = R.layout.argon_widget
    open val hasPrevButton: Boolean = true
    open val hasStatusBadge: Boolean = true
    open val artCornerRadiusPx: Float = 24f

    companion object {
        private const val PREFS_NAME = "ArgonWidgetState"
        private var cachedAmbientArtId: Int = 0
        private var cachedAmbientBackdrop: Bitmap? = null

        private fun getOrBuildAmbientBackdrop(artwork: Bitmap?): Bitmap? {
            val artHash = artwork?.takeIf { !it.isRecycled }?.let {
                System.identityHashCode(it)
            } ?: 0
            val existing = cachedAmbientBackdrop
            if (existing != null && !existing.isRecycled && cachedAmbientArtId == artHash) {
                return existing
            }
            val built = buildAmbientBackdropBitmap(artwork)
            if (built != null) {
                cachedAmbientArtId = artHash
                cachedAmbientBackdrop = built
            }
            return built
        }

        fun updateStateAndWidgets(
            context: Context,
            title: String,
            artist: String,
            isPlaying: Boolean,
            artwork: Bitmap? = null,
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putString("title", title)
                .putString("artist", artist)
                .putBoolean("isPlaying", isPlaying)
                .apply()

            val manager = AppWidgetManager.getInstance(context)
            updateProviderWidgets(
                context = context,
                manager = manager,
                providerClass = ArgonWidgetProvider::class.java,
                layoutResId = R.layout.argon_widget,
                hasPrevButton = true,
                hasStatusBadge = true,
                cornerPx = 24f,
                title = title,
                artist = artist,
                isPlaying = isPlaying,
                artwork = artwork,
            )
            updateProviderWidgets(
                context = context,
                manager = manager,
                providerClass = ArgonCompactWidgetProvider::class.java,
                layoutResId = R.layout.argon_widget_compact,
                hasPrevButton = false,
                hasStatusBadge = false,
                cornerPx = 20f,
                title = title,
                artist = artist,
                isPlaying = isPlaying,
                artwork = artwork,
            )
            updateProviderWidgets(
                context = context,
                manager = manager,
                providerClass = ArgonExpandedWidgetProvider::class.java,
                layoutResId = R.layout.argon_widget_expanded,
                hasPrevButton = true,
                hasStatusBadge = true,
                cornerPx = 28f,
                title = title,
                artist = artist,
                isPlaying = isPlaying,
                artwork = artwork,
            )
            updateLyricsProviderWidgets(
                context = context,
                manager = manager,
                title = title,
                artist = artist,
                isPlaying = isPlaying,
                artwork = artwork,
                prevLine = prefs.getString("lyricPrev", "") ?: "",
                currentLine = prefs.getString("lyricCurrent", "") ?: "",
                nextLine = prefs.getString("lyricNext", "") ?: "",
                isSynced = prefs.getBoolean("lyricSynced", false),
            )
            updateAmbientProviderWidgets(
                context = context,
                manager = manager,
                title = title,
                artist = artist,
                isPlaying = isPlaying,
                artwork = artwork,
                prevLine = prefs.getString("lyricPrev", "") ?: "",
                currentLine = prefs.getString("lyricCurrent", "") ?: "",
                nextLine = prefs.getString("lyricNext", "") ?: "",
                isSynced = prefs.getBoolean("lyricSynced", false),
            )
        }

        fun updateLiveLyrics(
            context: Context,
            prevLine: String,
            currentLine: String,
            nextLine: String,
            isSynced: Boolean,
            isPlaying: Boolean,
            title: String,
            artist: String,
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val editor = prefs.edit()
                .putString("lyricPrev", prevLine)
                .putString("lyricCurrent", currentLine)
                .putString("lyricNext", nextLine)
                .putBoolean("lyricSynced", isSynced)
                .putBoolean("isPlaying", isPlaying)
            if (title.isNotBlank()) editor.putString("title", title)
            if (artist.isNotBlank()) editor.putString("artist", artist)
            editor.apply()

            val manager = AppWidgetManager.getInstance(context)
            val lyricsIds = manager.getAppWidgetIds(ComponentName(context, ArgonLyricsWidgetProvider::class.java))
            val ambientIds = manager.getAppWidgetIds(ComponentName(context, ArgonAmbientWidgetProvider::class.java))
            if (lyricsIds.isEmpty() && ambientIds.isEmpty()) return

            val resolvedTitle = title.ifBlank { prefs.getString("title", "ArgonMusic") ?: "ArgonMusic" }
            val resolvedArtist = artist.ifBlank { prefs.getString("artist", "Tap to play music") ?: "Tap to play music" }
            val cachedArt = ArgonMediaService.activeInstance?.getCurrentArtworkBitmap()

            if (lyricsIds.isNotEmpty()) {
                updateLyricsProviderWidgets(
                    context = context,
                    manager = manager,
                    title = resolvedTitle,
                    artist = resolvedArtist,
                    isPlaying = isPlaying,
                    artwork = cachedArt,
                    prevLine = prevLine,
                    currentLine = currentLine,
                    nextLine = nextLine,
                    isSynced = isSynced,
                )
            }
            if (ambientIds.isNotEmpty()) {
                updateAmbientProviderWidgets(
                    context = context,
                    manager = manager,
                    title = resolvedTitle,
                    artist = resolvedArtist,
                    isPlaying = isPlaying,
                    artwork = cachedArt,
                    prevLine = prevLine,
                    currentLine = currentLine,
                    nextLine = nextLine,
                    isSynced = isSynced,
                )
            }
        }

        private fun updateLyricsProviderWidgets(
            context: Context,
            manager: AppWidgetManager,
            title: String,
            artist: String,
            isPlaying: Boolean,
            artwork: Bitmap?,
            prevLine: String,
            currentLine: String,
            nextLine: String,
            isSynced: Boolean,
        ) {
            val ids = manager.getAppWidgetIds(ComponentName(context, ArgonLyricsWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val roundedArt = artwork?.let { roundBitmapCorners(it, 18f) }
            for (appWidgetId in ids) {
                updateSingleLyricsWidget(
                    context = context,
                    manager = manager,
                    appWidgetId = appWidgetId,
                    title = title,
                    artist = artist,
                    isPlaying = isPlaying,
                    artwork = roundedArt,
                    prevLine = prevLine,
                    currentLine = currentLine,
                    nextLine = nextLine,
                    isSynced = isSynced,
                )
            }
        }

        fun updateSingleLyricsWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            title: String,
            artist: String,
            isPlaying: Boolean,
            artwork: Bitmap?,
            prevLine: String,
            currentLine: String,
            nextLine: String,
            isSynced: Boolean,
        ) {
            val views = RemoteViews(context.packageName, R.layout.argon_widget_lyrics)
            views.setTextViewText(R.id.widget_title, if (title.isNotBlank()) title else "ArgonMusic")
            views.setTextViewText(R.id.widget_artist, if (artist.isNotBlank()) artist else "Tap to play music")

            val badgeText = when {
                !isPlaying -> "PAUSED"
                isSynced -> "LIVE LYRICS"
                else -> "LYRICS"
            }
            views.setTextViewText(R.id.widget_status_badge, badgeText)
            views.setTextViewText(R.id.widget_lyric_prev, prevLine)
            views.setTextViewText(
                R.id.widget_lyric_current,
                currentLine.ifBlank {
                    if (title.isNotBlank() && title != "ArgonMusic") title else "Play a song for live synced lyrics"
                },
            )
            views.setTextViewText(R.id.widget_lyric_next, nextLine)

            views.setImageViewResource(
                R.id.widget_play_pause,
                if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
            )
            if (artwork != null) {
                views.setImageViewBitmap(R.id.widget_art, artwork)
            } else {
                views.setImageViewResource(R.id.widget_art, R.mipmap.ic_launcher)
            }
            val ambientBackdrop = getOrBuildAmbientBackdrop(artwork)
            if (ambientBackdrop != null && !ambientBackdrop.isRecycled) {
                views.setImageViewBitmap(R.id.widget_lyrics_ambient_bg, ambientBackdrop)
            }

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val openAppPi = PendingIntent.getActivity(context, 710, launchIntent, piFlags)
            views.setOnClickPendingIntent(R.id.widget_root, openAppPi)

            views.setOnClickPendingIntent(
                R.id.widget_play_pause,
                makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_TOGGLE_PLAY_PAUSE, 711),
            )
            views.setOnClickPendingIntent(
                R.id.widget_next,
                makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_NEXT, 712),
            )
            views.setOnClickPendingIntent(
                R.id.widget_prev,
                makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_PREV, 713),
            )

            manager.updateAppWidget(appWidgetId, views)
        }

        private fun extractDominantAccent(source: Bitmap?): Int {
            if (source == null || source.isRecycled) return Color.rgb(250, 45, 72)
            return try {
                val sample = Bitmap.createScaledBitmap(source, 16, 16, true)
                var rSum = 0.0
                var gSum = 0.0
                var bSum = 0.0
                var wSum = 0.0
                val hsv = FloatArray(3)
                for (y in 0 until 16) {
                    for (x in 0 until 16) {
                        val c = sample.getPixel(x, y)
                        Color.colorToHSV(c, hsv)
                        val sat = hsv[1].toDouble()
                        val v = hsv[2].toDouble()
                        val w = (0.2 + sat * 2.4) * if (v in 0.14..0.92) 1.0 else 0.25
                        rSum += Color.red(c) * w
                        gSum += Color.green(c) * w
                        bSum += Color.blue(c) * w
                        wSum += w
                    }
                }
                if (sample !== source && !sample.isRecycled) sample.recycle()
                if (wSum <= 0.0) return Color.rgb(250, 45, 72)
                val raw = Color.rgb(
                    (rSum / wSum).toInt().coerceIn(0, 255),
                    (gSum / wSum).toInt().coerceIn(0, 255),
                    (bSum / wSum).toInt().coerceIn(0, 255),
                )
                Color.colorToHSV(raw, hsv)
                hsv[1] = hsv[1].coerceIn(0.45f, 0.92f)
                hsv[2] = hsv[2].coerceIn(0.55f, 0.92f)
                Color.HSVToColor(hsv)
            } catch (_: Throwable) {
                Color.rgb(250, 45, 72)
            }
        }

        private fun buildAmbientBackdropBitmap(artwork: Bitmap?): Bitmap? {
            return try {
                val w = 480
                val h = 340
                val radius = 44f
                val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(out)
                val rect = RectF(0f, 0f, w.toFloat(), h.toFloat())
                val maskPaint = Paint(Paint.ANTI_ALIAS_FLAG)
                canvas.drawRoundRect(rect, radius, radius, maskPaint)

                val layer = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                val lc = Canvas(layer)
                val accent = extractDominantAccent(artwork)
                val darkAccent = Color.argb(
                    255,
                    (Color.red(accent) * 0.28f).toInt(),
                    (Color.green(accent) * 0.28f).toInt(),
                    (Color.blue(accent) * 0.28f).toInt(),
                )
                val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f, 0f, w.toFloat(), h.toFloat(),
                        intArrayOf(Color.rgb(9, 9, 14), darkAccent, Color.rgb(8, 10, 16)),
                        floatArrayOf(0f, 0.55f, 1f),
                        Shader.TileMode.CLAMP,
                    )
                }
                lc.drawRect(rect, bgPaint)

                // Soft dreamy cover-art color wash (downscaled -> upscaled for smooth GPU-free blur)
                if (artwork != null && !artwork.isRecycled) {
                    val tiny = Bitmap.createScaledBitmap(artwork, 24, 24, true)
                    val artPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                        alpha = 88
                    }
                    lc.drawBitmap(tiny, null, rect, artPaint)
                    if (tiny !== artwork && !tiny.isRecycled) tiny.recycle()
                }

                // Dual luminous ambient corona blooms
                val glow1 = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = RadialGradient(
                        w * 0.78f, h * 0.22f, w * 0.62f,
                        intArrayOf(
                            Color.argb(135, Color.red(accent), Color.green(accent), Color.blue(accent)),
                            Color.TRANSPARENT,
                        ),
                        null,
                        Shader.TileMode.CLAMP,
                    )
                }
                lc.drawRect(rect, glow1)

                val glow2 = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = RadialGradient(
                        w * 0.18f, h * 0.78f, w * 0.52f,
                        intArrayOf(Color.argb(72, 96, 165, 250), Color.TRANSPARENT),
                        null,
                        Shader.TileMode.CLAMP,
                    )
                }
                lc.drawRect(rect, glow2)

                // Dark readability vignette for crisp clock & lyrics
                val vig = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f, 0f, 0f, h.toFloat(),
                        intArrayOf(Color.argb(120, 4, 4, 8), Color.argb(85, 6, 6, 12), Color.argb(175, 4, 4, 8)),
                        floatArrayOf(0f, 0.45f, 1f),
                        Shader.TileMode.CLAMP,
                    )
                }
                lc.drawRect(rect, vig)

                // Clip into rounded corners
                maskPaint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
                canvas.drawBitmap(layer, 0f, 0f, maskPaint)
                layer.recycle()

                // Luminous ambient perimeter bezel rim
                val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 3.2f
                    color = Color.argb(145, Color.red(accent), Color.green(accent), Color.blue(accent))
                }
                val inset = RectF(1.6f, 1.6f, w - 1.6f, h - 1.6f)
                canvas.drawRoundRect(inset, radius - 1.6f, radius - 1.6f, rimPaint)
                out
            } catch (_: Throwable) {
                null
            }
        }

        private fun updateAmbientProviderWidgets(
            context: Context,
            manager: AppWidgetManager,
            title: String,
            artist: String,
            isPlaying: Boolean,
            artwork: Bitmap?,
            prevLine: String,
            currentLine: String,
            nextLine: String,
            isSynced: Boolean,
        ) {
            val ids = manager.getAppWidgetIds(ComponentName(context, ArgonAmbientWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val roundedArt = artwork?.let { roundBitmapCorners(it, 18f) }
            val ambientBackdrop = buildAmbientBackdropBitmap(artwork)
            for (appWidgetId in ids) {
                updateSingleAmbientWidget(
                    context = context,
                    manager = manager,
                    appWidgetId = appWidgetId,
                    title = title,
                    artist = artist,
                    isPlaying = isPlaying,
                    artwork = roundedArt,
                    ambientBackdrop = ambientBackdrop,
                    prevLine = prevLine,
                    currentLine = currentLine,
                    nextLine = nextLine,
                    isSynced = isSynced,
                )
            }
        }

        fun updateSingleAmbientWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            title: String,
            artist: String,
            isPlaying: Boolean,
            artwork: Bitmap?,
            ambientBackdrop: Bitmap?,
            prevLine: String,
            currentLine: String,
            nextLine: String,
            isSynced: Boolean,
        ) {
            val views = RemoteViews(context.packageName, R.layout.argon_widget_ambient)
            if (ambientBackdrop != null) {
                views.setImageViewBitmap(R.id.widget_ambient_backdrop, ambientBackdrop)
            }
            views.setTextViewText(R.id.widget_title, if (title.isNotBlank()) title else "ArgonMusic")
            views.setTextViewText(R.id.widget_artist, if (artist.isNotBlank()) artist else "Tap to play music")

            val badgeText = when {
                !isPlaying -> "AMBIENT â€¢ PAUSED"
                isSynced -> "AMBIENT â€¢ LIVE"
                else -> "AMBIENT"
            }
            views.setTextViewText(R.id.widget_status_badge, badgeText)
            views.setTextViewText(R.id.widget_lyric_prev, prevLine)
            views.setTextViewText(
                R.id.widget_lyric_current,
                currentLine.ifBlank {
                    if (title.isNotBlank() && title != "ArgonMusic") title else "Play a song for live ambient lyrics"
                },
            )
            views.setTextViewText(R.id.widget_lyric_next, nextLine)

            views.setImageViewResource(
                R.id.widget_play_pause,
                if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
            )
            if (artwork != null) {
                views.setImageViewBitmap(R.id.widget_art, artwork)
            } else {
                views.setImageViewResource(R.id.widget_art, R.mipmap.ic_launcher)
            }

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val openAppPi = PendingIntent.getActivity(context, 720, launchIntent, piFlags)
            views.setOnClickPendingIntent(R.id.widget_root, openAppPi)

            views.setOnClickPendingIntent(
                R.id.widget_play_pause,
                makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_TOGGLE_PLAY_PAUSE, 721),
            )
            views.setOnClickPendingIntent(
                R.id.widget_next,
                makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_NEXT, 722),
            )
            views.setOnClickPendingIntent(
                R.id.widget_prev,
                makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_PREV, 723),
            )

            manager.updateAppWidget(appWidgetId, views)
        }

        private fun updateProviderWidgets(
            context: Context,
            manager: AppWidgetManager,
            providerClass: Class<*>,
            layoutResId: Int,
            hasPrevButton: Boolean,
            hasStatusBadge: Boolean,
            cornerPx: Float,
            title: String,
            artist: String,
            isPlaying: Boolean,
            artwork: Bitmap?,
        ) {
            val ids = manager.getAppWidgetIds(ComponentName(context, providerClass))
            if (ids.isEmpty()) return
            val roundedArt = artwork?.let { roundBitmapCorners(it, cornerPx) }
            for (appWidgetId in ids) {
                updateSingleWidget(
                    context = context,
                    manager = manager,
                    appWidgetId = appWidgetId,
                    layoutResId = layoutResId,
                    hasPrevButton = hasPrevButton,
                    hasStatusBadge = hasStatusBadge,
                    title = title,
                    artist = artist,
                    isPlaying = isPlaying,
                    artwork = roundedArt,
                )
            }
        }

        private fun roundBitmapCorners(source: Bitmap, cornerRadiusPx: Float): Bitmap {
            if (source.isRecycled) return source
            return try {
                val size = minOf(source.width, source.height).coerceIn(64, 320)
                val scaled = if (source.width != size || source.height != size) {
                    Bitmap.createScaledBitmap(source, size, size, true)
                } else {
                    source
                }
                val output = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(output)
                val paint = Paint(Paint.ANTI_ALIAS_FLAG)
                val rect = Rect(0, 0, size, size)
                val rectF = RectF(rect)
                canvas.drawARGB(0, 0, 0, 0)
                canvas.drawRoundRect(rectF, cornerRadiusPx, cornerRadiusPx, paint)
                paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
                canvas.drawBitmap(scaled, rect, rect, paint)
                if (scaled !== source && !scaled.isRecycled) {
                    scaled.recycle()
                }
                output
            } catch (_: Throwable) {
                source
            }
        }

        private fun makeServiceActionPendingIntent(
            context: Context,
            action: String,
            requestCode: Int,
        ): PendingIntent {
            val intent = Intent(context, ArgonMediaService::class.java).apply {
                this.action = action
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                PendingIntent.getForegroundService(context, requestCode, intent, flags)
            } else {
                PendingIntent.getService(context, requestCode, intent, flags)
            }
        }

        fun updateSingleWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            layoutResId: Int,
            hasPrevButton: Boolean,
            hasStatusBadge: Boolean,
            title: String,
            artist: String,
            isPlaying: Boolean,
            artwork: Bitmap? = null,
        ) {
            val views = RemoteViews(context.packageName, layoutResId)
            views.setTextViewText(R.id.widget_title, if (title.isNotBlank()) title else "ArgonMusic")
            views.setTextViewText(R.id.widget_artist, if (artist.isNotBlank()) artist else "Tap to play music")
            if (hasStatusBadge) {
                views.setTextViewText(
                    R.id.widget_status_badge,
                    if (isPlaying) "NOW PLAYING" else "PAUSED",
                )
            }
            views.setImageViewResource(
                R.id.widget_play_pause,
                if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
            )
            if (artwork != null) {
                views.setImageViewBitmap(R.id.widget_art, artwork)
            } else {
                views.setImageViewResource(R.id.widget_art, R.mipmap.ic_launcher)
            }

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val openAppPi = PendingIntent.getActivity(context, 700, launchIntent, piFlags)
            views.setOnClickPendingIntent(R.id.widget_root, openAppPi)

            views.setOnClickPendingIntent(
                R.id.widget_play_pause,
                makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_TOGGLE_PLAY_PAUSE, 701),
            )
            views.setOnClickPendingIntent(
                R.id.widget_next,
                makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_NEXT, 702),
            )
            if (hasPrevButton) {
                views.setOnClickPendingIntent(
                    R.id.widget_prev,
                    makeServiceActionPendingIntent(context, ArgonMediaService.ACTION_PREV, 703),
                )
            }

            manager.updateAppWidget(appWidgetId, views)
        }
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val title = prefs.getString("title", "ArgonMusic") ?: "ArgonMusic"
        val artist = prefs.getString("artist", "Tap to open ArgonMusic") ?: "Tap to open ArgonMusic"
        val isPlaying = prefs.getBoolean("isPlaying", false)
        val cachedArt = ArgonMediaService.activeInstance?.getCurrentArtworkBitmap()
            ?.let { roundBitmapCorners(it, artCornerRadiusPx) }

        for (appWidgetId in appWidgetIds) {
            updateSingleWidget(
                context = context,
                manager = appWidgetManager,
                appWidgetId = appWidgetId,
                layoutResId = layoutResId,
                hasPrevButton = hasPrevButton,
                hasStatusBadge = hasStatusBadge,
                title = title,
                artist = artist,
                isPlaying = isPlaying,
                artwork = cachedArt,
            )
        }
    }
}

/**
 * Compact 3x1 Pill Home Screen Widget.
 */
class ArgonCompactWidgetProvider : ArgonWidgetProvider() {
    override val layoutResId: Int = R.layout.argon_widget_compact
    override val hasPrevButton: Boolean = false
    override val hasStatusBadge: Boolean = false
    override val artCornerRadiusPx: Float = 20f
}

/**
 * Expanded 4x2 Stage Home Screen Widget with large artwork and full controls.
 */
class ArgonExpandedWidgetProvider : ArgonWidgetProvider() {
    override val layoutResId: Int = R.layout.argon_widget_expanded
    override val hasPrevButton: Boolean = true
    override val hasStatusBadge: Boolean = true
    override val artCornerRadiusPx: Float = 28f
}

/**
 * Live Synced Lyrics 4x2 Home Screen Widget showing real-time previous, active, and upcoming lyric lines.
 */
class ArgonLyricsWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val prefs = context.getSharedPreferences("ArgonWidgetState", Context.MODE_PRIVATE)
        val title = prefs.getString("title", "ArgonMusic") ?: "ArgonMusic"
        val artist = prefs.getString("artist", "Tap to play music") ?: "Tap to play music"
        val isPlaying = prefs.getBoolean("isPlaying", false)
        val prevLine = prefs.getString("lyricPrev", "") ?: ""
        val currentLine = prefs.getString("lyricCurrent", "") ?: ""
        val nextLine = prefs.getString("lyricNext", "") ?: ""
        val isSynced = prefs.getBoolean("lyricSynced", false)
        val cachedArt = ArgonMediaService.activeInstance?.getCurrentArtworkBitmap()

        for (appWidgetId in appWidgetIds) {
            ArgonWidgetProvider.updateSingleLyricsWidget(
                context = context,
                manager = appWidgetManager,
                appWidgetId = appWidgetId,
                title = title,
                artist = artist,
                isPlaying = isPlaying,
                artwork = cachedArt,
                prevLine = prevLine,
                currentLine = currentLine,
                nextLine = nextLine,
                isSynced = isSynced,
            )
        }
    }
}

/**
 * Ambient Display 4x3 Home Screen Widget with lock-style clock, dynamic album-art glow backdrop,
 * live synced lyrics spotlight, and frosted glass playback controls.
 */
class ArgonAmbientWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val prefs = context.getSharedPreferences("ArgonWidgetState", Context.MODE_PRIVATE)
        val title = prefs.getString("title", "ArgonMusic") ?: "ArgonMusic"
        val artist = prefs.getString("artist", "Tap to play music") ?: "Tap to play music"
        val isPlaying = prefs.getBoolean("isPlaying", false)
        val prevLine = prefs.getString("lyricPrev", "") ?: ""
        val currentLine = prefs.getString("lyricCurrent", "") ?: ""
        val nextLine = prefs.getString("lyricNext", "") ?: ""
        val isSynced = prefs.getBoolean("lyricSynced", false)
        val cachedArt = ArgonMediaService.activeInstance?.getCurrentArtworkBitmap()

        ArgonWidgetProvider.updateStateAndWidgets(
            context = context,
            title = title,
            artist = artist,
            isPlaying = isPlaying,
            artwork = cachedArt,
        )
        if (currentLine.isNotBlank() || prevLine.isNotBlank() || nextLine.isNotBlank()) {
            ArgonWidgetProvider.updateLiveLyrics(
                context = context,
                prevLine = prevLine,
                currentLine = currentLine,
                nextLine = nextLine,
                isSynced = isSynced,
                isPlaying = isPlaying,
                title = title,
                artist = artist,
            )
        }
    }
}
