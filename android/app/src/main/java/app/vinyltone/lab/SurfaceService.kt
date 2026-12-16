package app.vinyltone.lab

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.*
import android.media.session.*
import android.os.*
import android.os.Process
import java.util.concurrent.Executors

/** Follows only the token selected by the profile. Never requests audio focus. */
class SurfaceService : Service() {
    companion object {
        @Volatile var audible = false
            private set
        @Volatile var failed = false
        @Volatile var muted = false
    }
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var player: MediaController? = null
    private var playing = false
    @Volatile private var generation = 0
    @Volatile private var transitions = 0
    private val timeout = Runnable { play(false) }
    private val callback = object : MediaController.Callback() {
        override fun onSessionDestroyed() { play(false); stopSelf() }
        override fun onAudioInfoChanged(info: MediaController.PlaybackInfo) = sync()
        override fun onPlaybackStateChanged(state: PlaybackState?) = sync()
    }
    private fun sync() {
        main.removeCallbacks(timeout)
        val current = player
        if (current?.playbackInfo?.playbackType != MediaController.PlaybackInfo.PLAYBACK_TYPE_LOCAL) {
            play(false)
            return
        }
        when (current.playbackState?.state) {
            PlaybackState.STATE_PLAYING -> play(true)
            PlaybackState.STATE_BUFFERING, PlaybackState.STATE_SKIPPING_TO_NEXT,
            PlaybackState.STATE_SKIPPING_TO_PREVIOUS -> if (playing) {
                transitions++
                main.postDelayed(timeout, 650)
            }
            else -> play(false)
        }
    }
    private fun play(on: Boolean) {
        if (playing == on) return
        playing = on
        val id = ++generation
        if (on) worker.execute {
            try {
                if (id == generation) output(id)
            } catch (e: Exception) {
                android.util.Log.w("VinylTone","Record noise unavailable",e)
                main.post { if (id == generation) { failed = true; stopSelf() } }
            }
        }
    }
    private fun output(id: Int) {
        Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
        val stereo = AudioFormat.CHANNEL_OUT_STEREO
        val encoding = AudioFormat.ENCODING_PCM_FLOAT
        val track = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(48000).setChannelMask(stereo)
                .setEncoding(encoding).build())
            .setBufferSizeInBytes(maxOf(11520,AudioTrack.getMinBufferSize(48000,stereo,encoding))).build()
        try {
            val groove = Groove(System.nanoTime().toInt())
            val block = FloatArray(960)
            var last = transitions
            track.play()
            while (true) {
                val s = Lab.settings
                val off = id != generation || muted || Lab.demo || s.bypass || s.noise <= 0f
                val change = transitions
                groove.render(block,if (off) 0f else s.noise,s.profile,-1f,change != last)
                last = change
                if (off) for (i in block.indices) block[i] *= 1f - i.toFloat()/block.size
                var offset = 0
                while (offset < block.size) {
                    val n = track.write(block,offset,block.size-offset,AudioTrack.WRITE_BLOCKING)
                    check(n > 0)
                    offset += n
                }
                if (off) break
                audible = true
            }
            track.stop()
        } finally {
            audible = false
            track.release()
        }
    }
    override fun onBind(intent: Intent?) = null
    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "mute") muted = true
        val token = intent?.getParcelableExtra<MediaSession.Token>("token")
        if (token == null || muted) { stopSelf(); return START_NOT_STICKY }
        try {
            val channel = "surface"
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(channel,Words["recordNoise"],NotificationManager.IMPORTANCE_LOW))
            val stop = PendingIntent.getService(this,0,Intent(this,javaClass).setAction("mute"),PendingIntent.FLAG_IMMUTABLE)
            val note = Notification.Builder(this,channel).setSmallIcon(R.drawable.record)
                .setContentTitle("Vinyl Tone · "+Words["recordNoise"]).setOngoing(true)
                .addAction(Notification.Action.Builder(null,Words["stop"],stop).build()).build()
            startForeground(3,note,ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            detach()
            val controller = MediaController(this,token)
            player = controller
            controller.registerCallback(callback,main)
            sync()
        } catch (e: Exception) { failed = true; stopSelf() }
        return START_NOT_STICKY
    }
    private fun detach() {
        main.removeCallbacks(timeout)
        player?.unregisterCallback(callback)
        player = null
        play(false)
    }
    override fun onDestroy() {
        detach()
        worker.shutdown()
        super.onDestroy()
    }
}
