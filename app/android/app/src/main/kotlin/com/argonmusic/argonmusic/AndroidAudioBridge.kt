package com.argonmusic.argonmusic

import android.app.UiModeManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioMixerAttributes
import android.media.AudioTrack
import android.media.audiofx.AudioEffect
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs

/**
 * Native bridge for Android USB DAC Bit-Perfect AudioTrack output.
 *
 * On Android 14+ (API 34+), AudioManager.setPreferredMixerAttributes(MIXER_BEHAVIOR_BIT_PERFECT)
 * only engages when the AudioTrack itself is constructed with the exact AudioFormat (sample rate,
 * integer PCM encoding, channel mask) and AudioAttributes registered on the USB AudioDeviceInfo.
 * Standard cpal/oboe opens Shared f32 streams on Device(None), which fails format matching and
 * falls back into the OEM AudioFlinger mixer (e.g. locked at 384 kHz on ColorOS/OxygenOS).
 */
object AndroidAudioBridge {
    private const val TAG = "ArgonAudioBridge"

    private data class TrackSession(
        val track: AudioTrack,
        val deviceId: Int,
        val generation: Int,
        val deviceName: String,
        val diagnosticNote: String,
        val isBitPerfect: Boolean,
        val isMixerBypassed: Boolean,
        val isUsbBound: Boolean,
        val sampleRate: Int,
        val channels: Int,
        val encoding: Int,
        var floatScratch: FloatArray = FloatArray(0),
        var shortScratch: ShortArray = ShortArray(0),
    )

    private val nextHandle = AtomicInteger(1)
    private val sessions = ConcurrentHashMap<Int, TrackSession>()
    private val usbDeviceGeneration = AtomicInteger(1)
    private val callbackRegistered = AtomicBoolean(false)
    @Volatile
    private var appContextRef: Context? = null
    @Volatile
    var activeAudioSessionId: Int = 0
        private set

    fun broadcastAudioEffectSession(context: Context?, sessionId: Int, open: Boolean) {
        val ctx = context?.applicationContext ?: appContextRef ?: return
        if (sessionId <= 0) return
        try {
            val action = if (open) {
                AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION
            } else {
                AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION
            }
            val intent = Intent(action).apply {
                putExtra(AudioEffect.EXTRA_AUDIO_SESSION, sessionId)
                putExtra(AudioEffect.EXTRA_PACKAGE_NAME, ctx.packageName)
                putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
            }
            ctx.sendBroadcast(intent)
            Log.i(TAG, "Broadcast $action (sessionId=$sessionId, pkg=${ctx.packageName})")
        } catch (t: Throwable) {
            Log.w(TAG, "broadcastAudioEffectSession note: ${t.message}")
        }
    }

    private fun isUsbAudioDevice(info: AudioDeviceInfo): Boolean {
        return info.type == AudioDeviceInfo.TYPE_USB_DEVICE ||
            info.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
            info.type == AudioDeviceInfo.TYPE_USB_ACCESSORY
    }

    private fun ensureDeviceCallback(context: Context) {
        appContextRef = context.applicationContext
        if (!callbackRegistered.compareAndSet(false, true)) return
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            val handler = Handler(Looper.getMainLooper())
            am.registerAudioDeviceCallback(object : AudioDeviceCallback() {
                override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                    if (addedDevices?.any { isSelectableOutputDevice(it) } == true) {
                        val gen = usbDeviceGeneration.incrementAndGet()
                        Log.i(TAG, "Audio output device attached (gen=$gen)")
                    }
                }

                override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                    if (removedDevices?.any { isSelectableOutputDevice(it) } == true) {
                        val gen = usbDeviceGeneration.incrementAndGet()
                        Log.i(TAG, "Audio output device removed (gen=$gen)")
                    }
                }
            }, handler)
        } catch (t: Throwable) {
            Log.w(TAG, "Failed registering AudioDeviceCallback: ${t.message}")
        }
    }

    @JvmStatic
    fun isTvDevice(context: Context): Boolean {
        return try {
            val uiModeManager = context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
            if (uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) {
                return true
            }
            val pm = context.packageManager
            pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                @Suppress("DEPRECATION")
                pm.hasSystemFeature(PackageManager.FEATURE_TELEVISION)
        } catch (_: Throwable) {
            false
        }
    }

    @JvmStatic
    fun getUsbGeneration(context: Context): Int {
        ensureDeviceCallback(context)
        return usbDeviceGeneration.get()
    }

    private fun findUsbOutputDevice(am: AudioManager): AudioDeviceInfo? {
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        return outputs.firstOrNull { it.type == AudioDeviceInfo.TYPE_USB_DEVICE }
            ?: outputs.firstOrNull { it.type == AudioDeviceInfo.TYPE_USB_HEADSET }
            ?: outputs.firstOrNull { it.type == AudioDeviceInfo.TYPE_USB_ACCESSORY }
    }

    private fun mediaAudioAttributes(): AudioAttributes {
        return AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
    }

    private fun ratePriority(rate: Int, targetRate: Int): Long {
        if (rate == targetRate) return 0L
        if (targetRate > 0 && rate > targetRate && rate % targetRate == 0) {
            return 10L + (rate / targetRate).toLong()
        }
        if (rate > targetRate) {
            return 1_000L + (rate - targetRate).toLong()
        }
        return 10_000_000L + (targetRate - rate).toLong()
    }

    private fun encodingPriority(encoding: Int, sourceBitDepth: Int): Int {
        val pcm24 = if (Build.VERSION.SDK_INT >= 31) AudioFormat.ENCODING_PCM_24BIT_PACKED else -1
        val pcm32 = if (Build.VERSION.SDK_INT >= 31) AudioFormat.ENCODING_PCM_32BIT else -1
        return if (sourceBitDepth <= 16) {
            when (encoding) {
                AudioFormat.ENCODING_PCM_16BIT -> 0
                pcm24 -> 1
                pcm32 -> 2
                AudioFormat.ENCODING_PCM_FLOAT -> 3
                else -> 10
            }
        } else if (sourceBitDepth <= 24) {
            when (encoding) {
                pcm24 -> 0
                pcm32 -> 1
                AudioFormat.ENCODING_PCM_FLOAT -> 2
                AudioFormat.ENCODING_PCM_16BIT -> 3
                else -> 10
            }
        } else {
            when (encoding) {
                pcm32 -> 0
                AudioFormat.ENCODING_PCM_FLOAT -> 1
                pcm24 -> 2
                AudioFormat.ENCODING_PCM_16BIT -> 3
                else -> 10
            }
        }
    }

    private fun isSupportedPcmEncoding(encoding: Int): Boolean {
        if (encoding == AudioFormat.ENCODING_PCM_16BIT || encoding == AudioFormat.ENCODING_PCM_FLOAT) {
            return true
        }
        if (Build.VERSION.SDK_INT >= 31) {
            return encoding == AudioFormat.ENCODING_PCM_24BIT_PACKED ||
                encoding == AudioFormat.ENCODING_PCM_32BIT
        }
        return false
    }

    private fun bytesPerSampleForEncoding(encoding: Int): Int {
        if (Build.VERSION.SDK_INT >= 31) {
            if (encoding == AudioFormat.ENCODING_PCM_24BIT_PACKED) return 3
            if (encoding == AudioFormat.ENCODING_PCM_32BIT) return 4
        }
        return when (encoding) {
            AudioFormat.ENCODING_PCM_16BIT -> 2
            AudioFormat.ENCODING_PCM_FLOAT -> 4
            else -> 2
        }
    }

    private fun encodingLabel(encoding: Int): String {
        if (Build.VERSION.SDK_INT >= 31) {
            if (encoding == AudioFormat.ENCODING_PCM_24BIT_PACKED) return "24-bit"
            if (encoding == AudioFormat.ENCODING_PCM_32BIT) return "32-bit"
        }
        return when (encoding) {
            AudioFormat.ENCODING_PCM_16BIT -> "16-bit"
            AudioFormat.ENCODING_PCM_FLOAT -> "32-bit float"
            else -> "PCM"
        }
    }

    @JvmStatic
    fun clearPreferredMixerAttributes(context: Context) {
        if (Build.VERSION.SDK_INT < 34) return
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            val mediaAttrs = mediaAudioAttributes()
            val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            for (dev in outputs) {
                if (isUsbAudioDevice(dev)) {
                    try {
                        am.clearPreferredMixerAttributes(mediaAttrs, dev)
                    } catch (_: Throwable) {}
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "clearPreferredMixerAttributes error: ${t.message}")
        }
    }

    @JvmStatic
    fun configureBitPerfectDac(
        context: Context,
        targetSampleRate: Int,
        bitPerfect: Boolean,
        sourceBitDepth: Int = 24,
    ): Map<String, Any?> {
        ensureDeviceCallback(context)
        val out = hashMapOf<String, Any?>(
            "hasUsbDac" to false,
            "configured" to false,
            "deviceName" to "",
            "sampleRate" to targetSampleRate
        )
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return out
            val usbDev = findUsbOutputDevice(am) ?: return out
            out["hasUsbDac"] = true
            out["deviceName"] = usbDev.productName?.toString() ?: "USB DAC"

            if (Build.VERSION.SDK_INT >= 34) {
                val mediaAttrs = mediaAudioAttributes()
                if (!bitPerfect || targetSampleRate <= 0) {
                    am.clearPreferredMixerAttributes(mediaAttrs, usbDev)
                    return out
                }
                val supported = am.getSupportedMixerAttributes(usbDev)
                val candidates = supported
                    .filter {
                        it.format.channelCount == 2 && isSupportedPcmEncoding(it.format.encoding)
                    }
                    .sortedWith(
                        compareBy<AudioMixerAttributes>(
                            { if (it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT) 0 else 1 },
                            { ratePriority(it.format.sampleRate, targetSampleRate) },
                            { encodingPriority(it.format.encoding, sourceBitDepth) }
                        )
                    )
                val chosen = candidates.firstOrNull()
                if (chosen != null) {
                    val ok = am.setPreferredMixerAttributes(mediaAttrs, usbDev, chosen)
                    out["configured"] = ok && chosen.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
                    out["sampleRate"] = chosen.format.sampleRate
                    out["encoding"] = chosen.format.encoding
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "configureBitPerfectDac error: ${t.message}")
        }
        return out
    }

    /**
     * Opens an Android AudioTrack bound directly to the connected USB DAC.
     *
     * Returns an IntArray[8]:
     * [0] handle (>0 on success, 0 if no USB DAC or fallback to cpal should be used)
     * [1] actual sampleRate
     * [2] channels
     * [3] encoding (AudioFormat.ENCODING_PCM_*)
     * [4] isBitPerfect (1 if MIXER_BEHAVIOR_BIT_PERFECT confirmed at exact targetSampleRate)
     * [5] isMixerBypassed (1 if MIXER_BEHAVIOR_BIT_PERFECT confirmed)
     * [6] bufferFrames
     * [7] usbGeneration
     */
    @JvmStatic
    fun openUsbAudioTrack(
        context: Context,
        targetSampleRate: Int,
        targetChannels: Int,
        sourceBitDepth: Int,
        preferBitPerfect: Boolean,
    ): IntArray {
        ensureDeviceCallback(context)
        val gen = usbDeviceGeneration.get()
        val fail = intArrayOf(0, 0, 0, 0, 0, 0, 0, gen)
        if (!preferBitPerfect || targetSampleRate <= 0) {
            clearPreferredMixerAttributes(context)
            return fail
        }

        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return fail
        val usbDev = findUsbOutputDevice(am) ?: return fail
        val devName = usbDev.productName?.toString()?.takeIf { it.isNotBlank() } ?: "USB DAC"
        val chCount = if (targetChannels == 1) 1 else 2
        val mediaAttrs = mediaAudioAttributes()

        data class Candidate(
            val mixerAttr: AudioMixerAttributes?,
            val format: AudioFormat,
            val wantsBitPerfectMixer: Boolean,
        )

        val candidates = ArrayList<Candidate>()

        if (Build.VERSION.SDK_INT >= 34) {
            try {
                val supported = am.getSupportedMixerAttributes(usbDev)
                val matching = supported
                    .filter {
                        it.format.channelCount == chCount && isSupportedPcmEncoding(it.format.encoding)
                    }
                    .sortedWith(
                        compareBy<AudioMixerAttributes>(
                            { if (it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT) 0 else 1 },
                            { ratePriority(it.format.sampleRate, targetSampleRate) },
                            { encodingPriority(it.format.encoding, sourceBitDepth) }
                        )
                    )

                for (attr in matching) {
                    candidates.add(
                        Candidate(
                            mixerAttr = attr,
                            format = attr.format,
                            wantsBitPerfectMixer = attr.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
                        )
                    )
                }
            } catch (t: Throwable) {
                Log.w(TAG, "getSupportedMixerAttributes failed: ${t.message}")
            }
        }

        // Fallback candidates from AudioDeviceInfo capabilities (for devices where
        // getSupportedMixerAttributes is empty or Android < 14), so AudioTrack still
        // requests the exact file sample rate rather than cpal's shared 48kHz/384kHz default.
        val devRates = usbDev.sampleRates
            .filter { it >= 8000 }
            .distinct()
            .sortedBy { ratePriority(it, targetSampleRate) }
            .ifEmpty { listOf(targetSampleRate) }

        val devEncodings = usbDev.encodings
            .filter { isSupportedPcmEncoding(it) }
            .distinct()
            .sortedBy { encodingPriority(it, sourceBitDepth) }
            .ifEmpty {
                buildList {
                    if (Build.VERSION.SDK_INT >= 31) {
                        add(AudioFormat.ENCODING_PCM_32BIT)
                        add(AudioFormat.ENCODING_PCM_24BIT_PACKED)
                    }
                    add(AudioFormat.ENCODING_PCM_16BIT)
                    add(AudioFormat.ENCODING_PCM_FLOAT)
                }.sortedBy { encodingPriority(it, sourceBitDepth) }
            }

        val channelMask = if (chCount == 1) AudioFormat.CHANNEL_OUT_MONO else AudioFormat.CHANNEL_OUT_STEREO
        for (rate in devRates.take(3)) {
            for (enc in devEncodings) {
                val fmt = AudioFormat.Builder()
                    .setSampleRate(rate)
                    .setEncoding(enc)
                    .setChannelMask(channelMask)
                    .build()
                candidates.add(Candidate(mixerAttr = null, format = fmt, wantsBitPerfectMixer = false))
            }
        }

        for (cand in candidates) {
            var track: AudioTrack? = null
            try {
                var mixerVerifiedBitPerfect = false
                if (Build.VERSION.SDK_INT >= 34 && cand.mixerAttr != null) {
                    val setOk = am.setPreferredMixerAttributes(mediaAttrs, usbDev, cand.mixerAttr)
                    if (!setOk && cand.wantsBitPerfectMixer) {
                        continue
                    }
                    val active = am.getPreferredMixerAttributes(mediaAttrs, usbDev)
                    mixerVerifiedBitPerfect = setOk &&
                        active != null &&
                        active.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT &&
                        active.format.sampleRate == cand.format.sampleRate &&
                        active.format.encoding == cand.format.encoding
                } else if (Build.VERSION.SDK_INT >= 34) {
                    try {
                        am.clearPreferredMixerAttributes(mediaAttrs, usbDev)
                    } catch (_: Throwable) {}
                }

                val fmt = cand.format
                val chMaskForMinBuf = if (fmt.channelMask != AudioFormat.CHANNEL_INVALID) {
                    fmt.channelMask
                } else {
                    channelMask
                }
                val minBuf = AudioTrack.getMinBufferSize(fmt.sampleRate, chMaskForMinBuf, fmt.encoding)
                if (minBuf <= 0) {
                    continue
                }
                val frameBytes = chCount * bytesPerSampleForEncoding(fmt.encoding)
                val targetBytes = maxOf(minBuf * 2, (fmt.sampleRate / 10) * frameBytes)
                val alignedBytes = ((targetBytes + frameBytes - 1) / frameBytes) * frameBytes

                val builder = AudioTrack.Builder()
                    .setAudioAttributes(mediaAttrs)
                    .setAudioFormat(fmt)
                    .setBufferSizeInBytes(alignedBytes)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_NONE)

                track = builder.build()
                if (track.state != AudioTrack.STATE_INITIALIZED) {
                    track.release()
                    continue
                }

                track.preferredDevice = usbDev
                try { track.setVolume(AudioTrack.getMaxVolume()) } catch (_: Throwable) {}
                val actualRate = track.sampleRate
                val actualEnc = track.audioFormat
                val exactRate = actualRate == targetSampleRate
                val isBitPerfect = mixerVerifiedBitPerfect && exactRate
                val encLabel = encodingLabel(actualEnc)
                val note = when {
                    isBitPerfect ->
                        "Android USB Bit-Perfect active ($actualRate Hz • $encLabel direct to $devName)"
                    mixerVerifiedBitPerfect ->
                        "Android USB Bit-Perfect active at $actualRate Hz ($encLabel; source $targetSampleRate Hz) on $devName"
                    exactRate ->
                        "USB DAC AudioTrack at $actualRate Hz ($encLabel on $devName; OS HAL did not grant BIT_PERFECT)"
                    else ->
                        "USB DAC AudioTrack resampled to $actualRate Hz ($encLabel on $devName; source $targetSampleRate Hz)"
                }

                val handle = nextHandle.getAndIncrement()
                sessions[handle] = TrackSession(
                    track = track,
                    deviceId = usbDev.id,
                    generation = gen,
                    deviceName = devName,
                    diagnosticNote = note,
                    isBitPerfect = isBitPerfect,
                    isMixerBypassed = mixerVerifiedBitPerfect,
                    isUsbBound = true,
                    sampleRate = actualRate,
                    channels = chCount,
                    encoding = actualEnc,
                )
                Log.i(TAG, "Opened USB AudioTrack handle=$handle: $note")
                return intArrayOf(
                    handle,
                    actualRate,
                    chCount,
                    actualEnc,
                    if (isBitPerfect) 1 else 0,
                    if (mixerVerifiedBitPerfect) 1 else 0,
                    track.bufferSizeInFrames,
                    gen,
                )
            } catch (t: Throwable) {
                Log.w(TAG, "Candidate AudioTrack failed (${cand.format.sampleRate}Hz enc=${cand.format.encoding}): ${t.message}")
                try { track?.release() } catch (_: Throwable) {}
            }
        }

        return fail
    }

    private fun detectActiveDefaultDeviceName(am: AudioManager?, track: AudioTrack): String {
        try {
            val routed = track.routedDevice
            if (routed != null && routed.type != AudioDeviceInfo.TYPE_BUILTIN_SPEAKER) {
                val n = friendlyDeviceName(routed)
                if (n.isNotBlank()) return n
            }
        } catch (_: Throwable) {}
        try {
            val outputs = am?.getDevices(AudioManager.GET_DEVICES_OUTPUTS) ?: emptyArray()
            // Prefer active external sinks (Bluetooth A2DP/BLE -> USB -> Wired -> Speaker)
            val bt = outputs.firstOrNull {
                it.isSink && (it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    (Build.VERSION.SDK_INT >= 31 && it.type == AudioDeviceInfo.TYPE_BLE_HEADSET))
            }
            if (bt != null) return friendlyDeviceName(bt)
            val usb = outputs.firstOrNull { it.isSink && isUsbAudioDevice(it) }
            if (usb != null) return friendlyDeviceName(usb)
            val wired = outputs.firstOrNull {
                it.isSink && (it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET)
            }
            if (wired != null) return friendlyDeviceName(wired)
        } catch (_: Throwable) {}
        return "Phone Speaker"
    }

    /**
     * Primary Android media AudioTrack output (USAGE_MEDIA + CONTENT_TYPE_MUSIC + PERFORMANCE_MODE_NONE).
     * Routes through Android's full media audio pipeline (preserving full loudness, speaker tuning,
     * and Bluetooth/headphone DSP) and honors the user's 16-bit PCM vs 32-bit Float selection.
     */
    @JvmStatic
    fun openDefaultAudioTrack(
        context: Context,
        targetSampleRate: Int,
        targetChannels: Int,
        prefer16Bit: Boolean,
    ): IntArray {
        ensureDeviceCallback(context)
        val gen = usbDeviceGeneration.get()
        val fail = intArrayOf(0, 0, 0, 0, 0, 0, 0, gen)
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val chCount = if (targetChannels == 1) 1 else 2
        val channelMask = if (chCount == 1) AudioFormat.CHANNEL_OUT_MONO else AudioFormat.CHANNEL_OUT_STEREO
        val mediaAttrs = mediaAudioAttributes()

        val nativeMixerRate = try {
            am?.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)?.toIntOrNull()
        } catch (_: Throwable) {
            null
        }
        val rates = linkedSetOf<Int>()
        // Match Android AudioFlinger's native mixer rate first (typically 48 kHz) so Argon's
        // 64-bit Rubato sinc resampler handles rate conversion cleanly instead of Android's OS resampler.
        if (nativeMixerRate != null && nativeMixerRate in 44100..192000) {
            rates.add(nativeMixerRate)
        }
        rates.add(48000)
        if (targetSampleRate in 8000..192000) rates.add(targetSampleRate)
        rates.add(44100)

        val encodings = if (prefer16Bit) {
            listOf(AudioFormat.ENCODING_PCM_16BIT, AudioFormat.ENCODING_PCM_FLOAT)
        } else {
            listOf(AudioFormat.ENCODING_PCM_FLOAT, AudioFormat.ENCODING_PCM_16BIT)
        }

        for (rate in rates) {
            for (enc in encodings) {
                var track: AudioTrack? = null
                try {
                    val minBuf = AudioTrack.getMinBufferSize(rate, channelMask, enc)
                    if (minBuf <= 0) continue
                    val frameBytes = chCount * bytesPerSampleForEncoding(enc)
                    val targetBytes = maxOf(minBuf * 3, (rate / 8) * frameBytes)
                    val alignedBytes = ((targetBytes + frameBytes - 1) / frameBytes) * frameBytes

                    val fmt = AudioFormat.Builder()
                        .setSampleRate(rate)
                        .setEncoding(enc)
                        .setChannelMask(channelMask)
                        .build()

                    track = AudioTrack.Builder()
                        .setAudioAttributes(mediaAttrs)
                        .setAudioFormat(fmt)
                        .setBufferSizeInBytes(alignedBytes)
                        .setTransferMode(AudioTrack.MODE_STREAM)
                        .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_NONE)
                        .build()

                    if (track.state != AudioTrack.STATE_INITIALIZED) {
                        track.release()
                        continue
                    }

                    try { track.setVolume(AudioTrack.getMaxVolume()) } catch (_: Throwable) {}
                    val actualRate = track.sampleRate
                    val actualEnc = track.audioFormat
                    val devName = detectActiveDefaultDeviceName(am, track)
                    val note = "Android Media AudioTrack active ($actualRate Hz • ${encodingLabel(actualEnc)})"
                    val handle = nextHandle.getAndIncrement()
                    sessions[handle] = TrackSession(
                        track = track,
                        deviceId = 0,
                        generation = gen,
                        deviceName = devName,
                        diagnosticNote = note,
                        isBitPerfect = false,
                        isMixerBypassed = false,
                        isUsbBound = false,
                        sampleRate = actualRate,
                        channels = chCount,
                        encoding = actualEnc,
                    )
                    Log.i(TAG, "Opened Android Media AudioTrack handle=$handle: $note on $devName")
                    return intArrayOf(
                        handle,
                        actualRate,
                        chCount,
                        actualEnc,
                        0,
                        0,
                        track.bufferSizeInFrames,
                        gen,
                    )
                } catch (t: Throwable) {
                    Log.w(TAG, "Default AudioTrack candidate failed (${rate}Hz enc=$enc): ${t.message}")
                    try { track?.release() } catch (_: Throwable) {}
                }
            }
        }
        return fail
    }

    @JvmStatic
    fun playTrack(handle: Int): Boolean {
        val session = sessions[handle] ?: return false
        return try {
            val sid = session.track.audioSessionId
            if (sid > 0 && sid != activeAudioSessionId) {
                if (activeAudioSessionId > 0) {
                    broadcastAudioEffectSession(appContextRef, activeAudioSessionId, false)
                }
                activeAudioSessionId = sid
                broadcastAudioEffectSession(appContextRef, sid, true)
            } else if (sid > 0) {
                broadcastAudioEffectSession(appContextRef, sid, true)
            }
            session.track.play()
            true
        } catch (t: Throwable) {
            Log.e(TAG, "AudioTrack.play failed: ${t.message}")
            false
        }
    }

    @JvmStatic
    fun writeTrack(handle: Int, buffer: ByteBuffer, sizeInBytes: Int): Int {
        val session = sessions[handle] ?: return -1
        val track = session.track
        if (sizeInBytes <= 0) return 0
        return try {
            buffer.order(ByteOrder.LITTLE_ENDIAN)
            buffer.position(0)
            buffer.limit(sizeInBytes)
            // Use Android's canonical typed AudioTrack.write(FloatArray/ShortArray) for Float32
            // and PCM16 so OEM HALs (Qualcomm/Motorola) never misinterpret ByteBuffer float layout.
            if (session.encoding == AudioFormat.ENCODING_PCM_FLOAT) {
                val floatCount = sizeInBytes / 4
                if (floatCount <= 0) return 0
                if (session.floatScratch.size < floatCount) {
                    session.floatScratch = FloatArray(floatCount)
                }
                buffer.asFloatBuffer().get(session.floatScratch, 0, floatCount)
                var offset = 0
                while (offset < floatCount) {
                    if (track.playState != AudioTrack.PLAYSTATE_PLAYING) break
                    val written = track.write(
                        session.floatScratch,
                        offset,
                        floatCount - offset,
                        AudioTrack.WRITE_BLOCKING,
                    )
                    if (written < 0) return written
                    if (written == 0) break
                    offset += written
                }
                return offset * 4
            } else if (session.encoding == AudioFormat.ENCODING_PCM_16BIT) {
                val shortCount = sizeInBytes / 2
                if (shortCount <= 0) return 0
                if (session.shortScratch.size < shortCount) {
                    session.shortScratch = ShortArray(shortCount)
                }
                buffer.asShortBuffer().get(session.shortScratch, 0, shortCount)
                var offset = 0
                while (offset < shortCount) {
                    if (track.playState != AudioTrack.PLAYSTATE_PLAYING) break
                    val written = track.write(
                        session.shortScratch,
                        offset,
                        shortCount - offset,
                        AudioTrack.WRITE_BLOCKING,
                    )
                    if (written < 0) return written
                    if (written == 0) break
                    offset += written
                }
                return offset * 2
            }

            var offset = 0
            while (offset < sizeInBytes) {
                if (track.playState != AudioTrack.PLAYSTATE_PLAYING) {
                    break
                }
                val written = track.write(buffer, sizeInBytes - offset, AudioTrack.WRITE_BLOCKING)
                if (written < 0) {
                    return written
                }
                if (written == 0) {
                    break
                }
                offset += written
            }
            offset
        } catch (t: Throwable) {
            Log.w(TAG, "writeTrack error: ${t.message}")
            -1
        }
    }

    @JvmStatic
    fun stopTrack(handle: Int) {
        val session = sessions[handle] ?: return
        val sid = try { session.track.audioSessionId } catch (_: Throwable) { 0 }
        try {
            session.track.pause()
        } catch (_: Throwable) {}
        try {
            session.track.flush()
        } catch (_: Throwable) {}
        try {
            session.track.stop()
        } catch (_: Throwable) {}
        if (sid > 0 && sid == activeAudioSessionId) {
            broadcastAudioEffectSession(appContextRef, sid, false)
            activeAudioSessionId = 0
        }
    }

    @JvmStatic
    fun releaseTrack(handle: Int, context: Context, clearMixerIfIdle: Boolean) {
        appContextRef = context.applicationContext
        val session = sessions.remove(handle) ?: return
        val sid = try { session.track.audioSessionId } catch (_: Throwable) { 0 }
        if (sid > 0 && sid == activeAudioSessionId) {
            broadcastAudioEffectSession(context, sid, false)
            activeAudioSessionId = 0
        }
        try {
            session.track.release()
        } catch (_: Throwable) {}
        if (clearMixerIfIdle && sessions.isEmpty()) {
            clearPreferredMixerAttributes(context)
        }
    }

    @JvmStatic
    fun isUsbTrackValid(handle: Int): Boolean {
        val session = sessions[handle] ?: return false
        if (!session.isUsbBound) {
            return try {
                session.track.state == AudioTrack.STATE_INITIALIZED
            } catch (_: Throwable) {
                false
            }
        }
        if (usbDeviceGeneration.get() != session.generation) {
            return false
        }
        return try {
            val routed = session.track.routedDevice
            if (routed != null && !isUsbAudioDevice(routed)) {
                false
            } else {
                session.track.state == AudioTrack.STATE_INITIALIZED
            }
        } catch (_: Throwable) {
            false
        }
    }

    @JvmStatic
    fun getTrackDeviceName(handle: Int): String {
        return sessions[handle]?.deviceName ?: "USB DAC"
    }

    @JvmStatic
    fun getTrackDiagnosticNote(handle: Int): String {
        return sessions[handle]?.diagnosticNote ?: ""
    }

    private fun outputDeviceTypeString(type: Int): String {
        return when (type) {
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_WIRED_HEADSET -> "headphones"
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bluetooth"
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_ACCESSORY -> "usb"
            AudioDeviceInfo.TYPE_HDMI,
            AudioDeviceInfo.TYPE_HDMI_ARC,
            AudioDeviceInfo.TYPE_LINE_ANALOG,
            AudioDeviceInfo.TYPE_LINE_DIGITAL -> "hdmi"
            else -> {
                if (Build.VERSION.SDK_INT >= 31 &&
                    (type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                        type == AudioDeviceInfo.TYPE_BLE_SPEAKER ||
                        type == AudioDeviceInfo.TYPE_BLE_BROADCAST)
                ) {
                    "bluetooth"
                } else {
                    "other"
                }
            }
        }
    }

    private fun friendlyDeviceName(info: AudioDeviceInfo): String {
        val raw = info.productName?.toString()?.trim().orEmpty()
        val typeLabel = when (info.type) {
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Phone Speaker"
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "Wired Headphones"
            AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Wired Headset"
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "Bluetooth Audio"
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_ACCESSORY -> "USB DAC / Audio"
            AudioDeviceInfo.TYPE_HDMI,
            AudioDeviceInfo.TYPE_HDMI_ARC -> "HDMI Output"
            else -> "Audio Output"
        }
        if (info.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER) {
            return "Phone Speaker"
        }
        return if (raw.isNotEmpty() && !raw.equals(Build.MODEL, ignoreCase = true)) {
            raw
        } else {
            typeLabel
        }
    }

    private fun isSelectableOutputDevice(info: AudioDeviceInfo): Boolean {
        if (!info.isSink) return false
        return when (info.type) {
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_ACCESSORY,
            AudioDeviceInfo.TYPE_HDMI,
            AudioDeviceInfo.TYPE_HDMI_ARC,
            AudioDeviceInfo.TYPE_LINE_ANALOG,
            AudioDeviceInfo.TYPE_LINE_DIGITAL -> true
            else -> Build.VERSION.SDK_INT >= 31 &&
                (info.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    info.type == AudioDeviceInfo.TYPE_BLE_SPEAKER)
        }
    }

    /**
     * Lists selectable Android audio output devices as "id|name|type" strings.
     */
    @JvmStatic
    fun listOutputDevices(context: Context): Array<String> {
        ensureDeviceCallback(context)
        return try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                ?: return emptyArray()
            val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            val seen = HashSet<String>()
            val result = ArrayList<String>()
            for (dev in outputs) {
                if (!isSelectableOutputDevice(dev)) continue
                val name = friendlyDeviceName(dev).replace("|", " ")
                val typeStr = outputDeviceTypeString(dev.type)
                val dedupeKey = "$typeStr:$name"
                if (seen.add(dedupeKey)) {
                    result.add("${dev.id}|$name|$typeStr")
                }
            }
            result.toTypedArray()
        } catch (t: Throwable) {
            Log.w(TAG, "listOutputDevices error: ${t.message}")
            emptyArray()
        }
    }

    /**
     * Opens an Android AudioTrack explicitly routed to a specific AudioDeviceInfo ID.
     */
    @JvmStatic
    fun openAudioTrackForDevice(
        context: Context,
        deviceId: Int,
        targetSampleRate: Int,
        targetChannels: Int,
        prefer16Bit: Boolean,
    ): IntArray {
        ensureDeviceCallback(context)
        val gen = usbDeviceGeneration.get()
        val fail = intArrayOf(0, 0, 0, 0, 0, 0, 0, gen)
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return fail
        val targetDev = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .firstOrNull { it.id == deviceId && it.isSink }
            ?: return openDefaultAudioTrack(context, targetSampleRate, targetChannels, prefer16Bit)

        val chCount = if (targetChannels == 1) 1 else 2
        val channelMask = if (chCount == 1) AudioFormat.CHANNEL_OUT_MONO else AudioFormat.CHANNEL_OUT_STEREO
        val mediaAttrs = mediaAudioAttributes()
        val nativeMixerRate = try {
            am?.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)?.toIntOrNull()
        } catch (_: Throwable) {
            null
        }
        val rates = linkedSetOf<Int>()
        // Match Android AudioFlinger's native mixer rate first (typically 48 kHz) so Argon's
        // 64-bit Rubato sinc resampler handles rate conversion cleanly instead of Android's OS resampler.
        if (nativeMixerRate != null && nativeMixerRate in 44100..192000) {
            rates.add(nativeMixerRate)
        }
        rates.add(48000)
        if (targetSampleRate in 8000..192000) rates.add(targetSampleRate)
        rates.add(44100)
        val encodings = if (prefer16Bit) {
            listOf(AudioFormat.ENCODING_PCM_16BIT, AudioFormat.ENCODING_PCM_FLOAT)
        } else {
            listOf(AudioFormat.ENCODING_PCM_FLOAT, AudioFormat.ENCODING_PCM_16BIT)
        }

        for (rate in rates) {
            for (enc in encodings) {
                var track: AudioTrack? = null
                try {
                    val minBuf = AudioTrack.getMinBufferSize(rate, channelMask, enc)
                    if (minBuf <= 0) continue
                    val frameBytes = chCount * bytesPerSampleForEncoding(enc)
                    val targetBytes = maxOf(minBuf * 3, (rate / 8) * frameBytes)
                    val alignedBytes = ((targetBytes + frameBytes - 1) / frameBytes) * frameBytes

                    val fmt = AudioFormat.Builder()
                        .setSampleRate(rate)
                        .setEncoding(enc)
                        .setChannelMask(channelMask)
                        .build()

                    track = AudioTrack.Builder()
                        .setAudioAttributes(mediaAttrs)
                        .setAudioFormat(fmt)
                        .setBufferSizeInBytes(alignedBytes)
                        .setTransferMode(AudioTrack.MODE_STREAM)
                        .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_NONE)
                        .build()

                    if (track.state != AudioTrack.STATE_INITIALIZED) {
                        track.release()
                        continue
                    }

                    track.preferredDevice = targetDev
                    try { track.setVolume(AudioTrack.getMaxVolume()) } catch (_: Throwable) {}
                    val actualRate = track.sampleRate
                    val actualEnc = track.audioFormat
                    val devName = friendlyDeviceName(targetDev)
                    val note = "Routed to $devName ($actualRate Hz • ${encodingLabel(actualEnc)})"
                    val handle = nextHandle.getAndIncrement()
                    sessions[handle] = TrackSession(
                        track = track,
                        deviceId = targetDev.id,
                        generation = gen,
                        deviceName = devName,
                        diagnosticNote = note,
                        isBitPerfect = false,
                        isMixerBypassed = false,
                        isUsbBound = isUsbAudioDevice(targetDev),
                        sampleRate = actualRate,
                        channels = chCount,
                        encoding = actualEnc,
                    )
                    Log.i(TAG, "Opened routed Android AudioTrack handle=$handle -> $devName")
                    return intArrayOf(
                        handle,
                        actualRate,
                        chCount,
                        actualEnc,
                        0,
                        0,
                        track.bufferSizeInFrames,
                        gen,
                    )
                } catch (t: Throwable) {
                    Log.w(TAG, "Routed AudioTrack candidate failed (${rate}Hz enc=$enc): ${t.message}")
                    try { track?.release() } catch (_: Throwable) {}
                }
            }
        }
        return openDefaultAudioTrack(context, targetSampleRate, targetChannels, prefer16Bit)
    }
}
