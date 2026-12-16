package app.vinyltone.lab

import android.media.*
import android.os.Process
import kotlin.math.*

data class Settings @JvmOverloads constructor(val profile: Int = 1, val amount: Float = .65f, val noise: Float = .15f,
                    val tube: Int = 1, val drive: Float = .45f, val eq: Boolean = false,
                    val bypass: Boolean = false, val bands:List<Band> = Equalization.presets[3])

object Engine {
    init { System.loadLibrary("vinyltone") }
    external fun create(rate:Int): Long
    external fun response(bands:FloatArray):FloatArray
    external fun configure(handle: Long, profile: Int, amount: Float, noise: Float,
                           tube: Int, drive: Float, bands: FloatArray?)
    external fun render(handle: Long, pcm: FloatArray, frames: Int, levels: FloatArray)
    external fun locate(handle:Long,rpm:Int,pickup:Int,wear:Float,stamp:Int,seconds:Double,duration:Double)
    external fun destroy(handle: Long)
}

data class Reading(val rms: List<Float>, val peak: List<Float>, val route: String)

object Lab {
    @Volatile var groove=GrooveSetup()
    @Volatile var turn=0f
    @Volatile var settings = Settings()
    @Volatile var reading: Reading? = null
    @Volatile var status = "idle"
    @Volatile var demo = false

    fun startDemo() {
        if (demo) return
        stopDemo = false
        demo = true
        status = "…"
        Thread({
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
                val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
                val format = AudioFormat.Builder().setSampleRate(48000)
                    .setEncoding(AudioFormat.ENCODING_PCM_FLOAT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build()
                val track = AudioTrack.Builder().setAudioAttributes(attributes).setAudioFormat(format)
                    .setBufferSizeInBytes(max(19200, AudioTrack.getMinBufferSize(48000,
                        AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_FLOAT))).build()
                try {
                    val music = loop()
                    var offset = 0
                    track.play()
                    status = "Vinyl Tone · 48 kHz"
                    process({ demo }, { pcm ->
                        music.copyInto(pcm, 0, offset, offset + pcm.size)
                        offset = (offset + pcm.size) % music.size
                        pcm.size
                    }, track)
                } finally { track.release() }
                status = "idle"
            } catch (e: Exception) { status = "Vinyl Tone × · ${e.message}" }
            finally { reading = null; demo = false }
        }, "VinylDemo").start()
    }

    @Volatile var stopDemo = false

    // HostDSPTest runs synthetic PCM blocks without an Android output device.
    @JvmOverloads fun process(active: () -> Boolean, read: (FloatArray) -> Int, track: AudioTrack?, song: Song? = null) {
        val pcm = FloatArray(960)
        val dry = FloatArray(pcm.size)
        val levels = FloatArray(8)
        val peak = FloatArray(4)
        var last: Settings? = null
        var count = 0
        val rate=track?.sampleRate ?: 48000
        val handle=Engine.create(rate)
        var setup:GrooveSetup?=null
        var frames=0L
        check(handle != 0L)
        try {
            while (active() && (track == null || !demo || !stopDemo)) {
                val n = read(pcm)
                if (n <= 0) { if (!active()) break; error("PCM · $n") }
                check(n <= pcm.size && n % 2 == 0)
                val config=groove
                if(config!=setup){
                    setup=config
                    Engine.locate(handle,config.rpm,config.pickup,config.wear,song?.stamp ?: 0,
                        (song?.offset ?: 0.0)+frames.toDouble()/rate,song?.duration ?: 0.0)
                }
                val s = settings
                if (last != s) {
                    Engine.configure(handle,s.profile,s.amount,s.noise,s.tube,s.drive,if(s.eq) Equalization.pack(s.bands) else null)
                    last = s
                }
                // Keep filter state warm during A/B comparisons.
                if (s.bypass) pcm.copyInto(dry, endIndex=n)
                Engine.render(handle,pcm,n/2,levels)
                if (s.bypass) {
                    dry.copyInto(pcm, endIndex=n)
                    levels[2] = levels[0]
                    levels[3] = levels[1]
                    levels[6] = levels[4]
                    levels[7] = levels[5]
                }
                if (track != null) {
                    var written = 0
                    while (written < n && (!demo || !stopDemo)) {
                        val result = track.write(pcm,written,n-written,AudioTrack.WRITE_BLOCKING)
                        check(result > 0) { "AudioTrack · $result" }
                        written += result
                    }
                }
                frames+=n/2
                val played=track?.playbackHeadPosition?.toLong()?.and(0xffffffffL) ?: frames
                turn=(((song?.offset ?: 0.0)+played.toDouble()/rate)*config.degrees%360).toFloat()
                for (i in peak.indices) peak[i] = max(peak[i],levels[i+4])
                if (++count == 6) {
                    reading = Reading(levels.take(4), peak.toList(), when (track?.routedDevice?.type) {
                        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET,
                        AudioDeviceInfo.TYPE_BLE_SPEAKER -> "Bluetooth"
                        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
                        AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_WIRED_HEADSET -> "phones"
                        null -> if (track == null) "48 kHz" else "Audio"
                        else -> "Audio"
                    })
                    peak.fill(0f)
                    count = 0
                }
            }
        } finally { Engine.destroy(handle) }
    }

    // Original four-second stereo phrase with low notes, transients and upper harmonics.
    private fun loop(): FloatArray {
        val notes = doubleArrayOf(220.0,329.63,440.0,523.25,392.0,293.66,261.63,164.81)
        val buffer = FloatArray(48000*8)
        for (i in 0 until buffer.size/2) {
            val step = i/24000
            val t = (i%24000)/48000.0
            val a = 2*PI*notes[step]*t
            val env = min(1.0,t*160)*min(1.0,(0.5-t)*50)*exp(-5*t)
            val tone = sin(a)+.37*sin(2*a)+.15*sin(5*a)+.08*sin(11*a)
            val bass = .19*sin(.25*a)
            val pan = if (step%2 == 0) .28 else .16
            buffer[2*i] = ((tone*pan+bass)*env).toFloat()
            buffer[2*i+1] = ((tone*(.44-pan)+bass)*env).toFloat()
        }
        return buffer
    }
}

// Measure isolated, inaudible tones at the hardware band's centre. This estimates
// spectral colour at one input level, not the non-linear or time-varying effects.
object ToneCurve {
    fun measure(s: Settings, hz: IntArray): IntArray {
        val pcm = FloatArray(960)
        val levels = FloatArray(8)
        val gains = hz.map { frequency ->
            require(frequency in 1..24000)
            val handle = Engine.create(48000)
            check(handle != 0L)
            try {
                Engine.configure(handle,s.profile,s.amount,0f,s.tube,s.drive,if(s.eq) Equalization.pack(s.bands) else null)
                // Integer cycles in a 100 ms window, including at the lowest bands.
                val step = 2*PI*(frequency.coerceIn(20,22000)/10.0).roundToInt()/4800
                var input = 0.0
                var output = 0.0
                repeat(20) { block ->
                    for (i in 0 until 480) {
                        val v = (.125*sin(step*(block*480+i))).toFloat()
                        pcm[i*2] = v
                        pcm[i*2+1] = v
                        if (block >= 10) input += v*v
                    }
                    Engine.render(handle,pcm,480,levels)
                    if (block >= 10) for (i in pcm.indices step 2) output += pcm[i]*pcm[i]
                }
                (1000*log10(max(1e-9,output/input))).roundToInt()
            } finally { Engine.destroy(handle) }
        }
        // millibels, with headroom: never request a positive gain.
        val ceiling = max(0,gains.maxOrNull() ?: 0)
        return IntArray(hz.size) { (gains[it]-ceiling).coerceIn(-1200,0) }
    }
}
