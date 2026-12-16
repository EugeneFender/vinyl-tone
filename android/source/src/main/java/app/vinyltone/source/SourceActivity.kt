package app.vinyltone.source

import android.app.Activity
import android.content.Intent
import android.media.*
import android.media.audiofx.AudioEffect
import android.os.*
import android.widget.Button
import kotlin.math.*

/** Separate UID, no permissions. A bounded, quiet test signal with different L/R tones. */
class SourceActivity : Activity() {
    private var track: AudioTrack? = null
    private val timer = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(Button(this).apply {
            text = "Стоп · L 440 Гц / R 4000 Гц"
            setOnClickListener { finish() }
        })
        val signal = ShortArray(96000) {
            val hz = if (it % 2 == 0) 440 else 4000
            (sin(2 * PI * hz * (it/2) / 48000) * 2200).toInt().toShort()
        }
        val player = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(48000)
                .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
            .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(signal.size*2).build()
        track = player
        player.write(signal,0,signal.size)
        player.setLoopPoints(0,48000,179)
        announce(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION,player)
        player.addOnRoutingChangedListener(AudioRouting.OnRoutingChangedListener {
            android.util.Log.i("VinylFixture", "output=" + it.routedDevice?.type)
        },timer)
        player.play()
        timer.postDelayed({ android.util.Log.i("VinylFixture","output=" + player.routedDevice?.type) },500)
        timer.postDelayed({ finish() },180000)
    }

    private fun announce(action: String, player: AudioTrack) {
        sendBroadcast(Intent(action).setPackage("app.vinyltone.lab")
            .putExtra(AudioEffect.EXTRA_AUDIO_SESSION,player.audioSessionId)
            .putExtra(AudioEffect.EXTRA_PACKAGE_NAME,packageName))
    }

    override fun onDestroy() {
        timer.removeCallbacksAndMessages(null)
        track?.let {
            announce(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION,it)
            it.release()
        }
        super.onDestroy()
    }
}
