package app.untitledplayer

import android.content.Context
import android.media.AudioManager
import android.media.MediaCodecList
import android.media.Spatializer
import android.os.Build
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import io.github.anilbeesetti.nextlib.media3ext.ffdecoder.NextRenderersFactory
import java.nio.ByteBuffer
import kotlin.math.abs

const val ATMOS = "Dolby Atmos"
private val dolbyKinds = setOf(MimeTypes.AUDIO_E_AC3_JOC, MimeTypes.AUDIO_E_AC3, MimeTypes.AUDIO_AC3)

// How Atmos plays, and the loudness of each speaker
@OptIn(UnstableApi::class)
object Dolby {
    private lateinit var app: Context
    private val prefs get() = app.getSharedPreferences("dolby", Context.MODE_PRIVATE)

    // Front, center, bass, back left, back right
    val names = listOf("Front", "Center (mostly vocals)", "Bass", "Back left", "Back right")
    val tops = listOf(2f, 2f, 2f, 5f, 5f)
    var mode by mutableStateOf("auto"); private set
    var levels by mutableStateOf(List(5) { 1f }); private set
    var advanced by mutableStateOf(false); private set

    // What the player reports about the song playing now
    var decoder by mutableStateOf(""); private set
    var encoding by mutableStateOf(0); private set
    var channels by mutableStateOf(0); private set
    // The song itself has 5.1 or more, whatever it is being played as
    var surround by mutableStateOf(false); private set

    // Read on the sound thread
    @Volatile var volumes = FloatArray(8) { 1f }; private set
    @Volatile var stereo = false; private set
    @Volatile var changed = false; private set
    // The same, but redraws the screen when it changes
    val levelsOn get() = levels.any { abs(it - 1) > 0.02f }
    // Set by the service
    var reload: () -> Unit = {}
    var restyle: () -> Unit = {}

    fun start(c: Context) {
        app = c
        mode = prefs.getString("mode", "auto")!!
        advanced = prefs.getBoolean("advanced", false)
        levels = List(5) { prefs.getFloat("level$it", 1f) }
        apply()
    }

    // The app's own decoder gives plain 5.1, which is what makes stereo and speaker levels possible.
    // With nothing changed, the phone's Dolby decoder gets the song untouched.
    val plain get() = stereo || changed

    private fun apply() {
        val (front, center, bass, left, right) = levels
        // Android's order: front left, front right, center, bass, back left, back right, side left, side right
        volumes = floatArrayOf(front, front, center, bass, left, right, left, right)
        changed = levelsOn
        stereo = mode == "off"
    }

    fun choose(new: String) {
        if (new == mode) return
        val before = plain to stereo
        mode = new
        prefs.edit().putString("mode", new).apply()
        apply()
        restyle()
        if (before != plain to stereo) reload()
    }

    fun setLevel(i: Int, value: Float) = set(levels.toMutableList().also { it[i] = value })
    fun reset() = set(List(5) { 1f })
    private fun set(new: List<Float>) {
        val before = changed
        levels = new
        prefs.edit().apply { new.forEachIndexed { i, v -> putFloat("level$i", v) } }.apply()
        apply()
        if (before != changed) reload()
    }

    fun showAdvanced(on: Boolean) { advanced = on; prefs.edit().putBoolean("advanced", on).apply() }

    // "Atmos songs only" keeps stereo songs from being spread around you
    fun attributes(song: Track?): AudioAttributes = AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
        .setSpatializationBehavior(if (mode == "off" || mode == "only" && song?.badge != ATMOS) C.SPATIALIZATION_BEHAVIOR_NEVER else C.SPATIALIZATION_BEHAVIOR_AUTO)
        .build()

    val listener = object : AnalyticsListener {
        override fun onAudioDecoderInitialized(t: AnalyticsListener.EventTime, name: String, at: Long, took: Long) { decoder = name }
        override fun onAudioInputFormatChanged(t: AnalyticsListener.EventTime, f: Format, reuse: DecoderReuseEvaluation?) { surround = f.channelCount >= 6 }
        override fun onAudioTrackInitialized(t: AnalyticsListener.EventTime, c: AudioSink.AudioTrackConfig) {
            encoding = c.encoding
            channels = Integer.bitCount(c.channelConfig)
            // Sent to the speaker still packed, so no decoder on the phone is used
            if (encoding == C.ENCODING_E_AC3 || encoding == C.ENCODING_E_AC3_JOC || encoding == C.ENCODING_AC3) decoder = ""
        }
    }

    // For the Right now list

    private val spatializer: Spatializer? get() =
        if (Build.VERSION.SDK_INT >= 32) app.getSystemService(AudioManager::class.java).spatializer else null

    fun spatial(): String {
        val s = spatializer ?: return "Needs Android 13"
        return when {
            Build.VERSION.SDK_INT < 32 || s.immersiveAudioLevel == Spatializer.SPATIALIZER_IMMERSIVE_LEVEL_NONE -> "Not on this phone"
            !s.isAvailable -> "Not with this speaker"
            !s.isEnabled -> "Off in phone settings"
            else -> "On"
        }
    }

    fun phoneDecoder(): Boolean = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { c ->
        !c.isEncoder && c.supportedTypes.any { it.equals(MimeTypes.AUDIO_E_AC3_JOC, true) || it.equals(MimeTypes.AUDIO_E_AC3, true) }
    }

    fun output(): String {
        val audio = app.getSystemService(AudioManager::class.java)
        val here = if (Build.VERSION.SDK_INT >= 33)
            audio.getAudioDevicesForAttributes(android.media.AudioAttributes.Builder().setUsage(android.media.AudioAttributes.USAGE_MEDIA).build()).firstOrNull() else null
        if (here != null) return if (here.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER) "Phone speakers" else here.productName.toString()
        @Suppress("DEPRECATION")
        return (app.getSystemService(Context.MEDIA_ROUTER_SERVICE) as android.media.MediaRouter).getSelectedRoute(android.media.MediaRouter.ROUTE_TYPE_LIVE_AUDIO)?.name?.toString() ?: "Unknown"
    }

    fun playingAs(song: Track?): String = when {
        song == null || !Playback.isPlaying -> "Not playing"
        encoding == C.ENCODING_E_AC3_JOC -> "Dolby Atmos"
        encoding == C.ENCODING_E_AC3 || encoding == C.ENCODING_AC3 -> if (song.badge == ATMOS) "Dolby Atmos" else "Dolby Audio"
        // Phones with Dolby built in unpack the song themselves
        song.badge == ATMOS && mode != "off" && !levelsOn && decoder.isNotEmpty() && !decoder.contains("ffmpeg", true) -> "Dolby Atmos (phone's decoder)"
        surround && mode == "off" -> "Stereo"
        channels >= 6 && spatial() == "On" -> "Spatial Audio"
        channels >= 6 -> "Surround"
        channels == 1 -> "Mono"
        else -> "Stereo"
    }
}

@OptIn(UnstableApi::class)
class Decoders(c: Context) : NextRenderersFactory(c) {
    init {
        // The phone's own decoders come first, which keeps Atmos working where the phone has it
        setExtensionRendererMode(EXTENSION_RENDERER_MODE_ON)
        setEnableDecoderFallback(true)
        setMediaCodecSelector { kind, secure, tunneling ->
            if (Dolby.plain && kind in dolbyKinds) emptyList() else MediaCodecSelector.DEFAULT.getDecoderInfos(kind, secure, tunneling)
        }
    }

    override fun buildAudioSink(c: Context, float: Boolean, speed: Boolean): AudioSink {
        val sink = DefaultAudioSink.Builder(c).setAudioProcessors(arrayOf<AudioProcessor>(SpeakerLevels())).build()
        return object : ForwardingAudioSink(sink) {
            private fun blocked(f: Format) = Dolby.plain && f.sampleMimeType in dolbyKinds
            override fun supportsFormat(f: Format) = !blocked(f) && super.supportsFormat(f)
            override fun getFormatSupport(f: Format) = if (blocked(f)) AudioSink.SINK_FORMAT_UNSUPPORTED else super.getFormatSupport(f)
        }
    }
}

// Changes how loud each speaker is, or folds 5.1 down to stereo
@OptIn(UnstableApi::class)
class SpeakerLevels : BaseAudioProcessor() {
    private var fold = false

    override fun onConfigure(f: AudioFormat): AudioFormat {
        if (f.encoding != C.ENCODING_PCM_16BIT || f.channelCount !in listOf(6, 8) || !Dolby.plain) return AudioFormat.NOT_SET
        fold = Dolby.stereo
        return if (fold) AudioFormat(f.sampleRate, 2, C.ENCODING_PCM_16BIT) else f
    }

    override fun queueInput(input: ByteBuffer) {
        val count = inputAudioFormat.channelCount
        val frames = input.remaining() / (count * 2)
        val out = replaceOutputBuffer(frames * (if (fold) 2 else count) * 2)
        val v = Dolby.volumes
        val s = FloatArray(count)
        repeat(frames) {
            for (c in 0 until count) s[c] = input.short * v[c]
            if (fold) {
                val sides = count == 8
                out.put16(0.7f * s[0] + 0.5f * s[2] + 0.5f * (s[4] + if (sides) s[6] else 0f))
                out.put16(0.7f * s[1] + 0.5f * s[2] + 0.5f * (s[5] + if (sides) s[7] else 0f))
            } else for (c in 0 until count) out.put16(s[c])
        }
        out.flip()
    }

    private fun ByteBuffer.put16(x: Float) { putShort(x.coerceIn(-32768f, 32767f).toInt().toShort()) }
}
