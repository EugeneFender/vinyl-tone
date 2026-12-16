package app.vinyltone.lab

import android.app.*
import android.content.*
import android.content.pm.ServiceInfo
import android.media.*
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.*

class PlaybackService:Service() {
    private val main=Handler(Looper.getMainLooper())
    private lateinit var session:MediaSession
    private lateinit var launch:PendingIntent
    private var current=""
    private var position=-1
    private var art:android.graphics.Bitmap?=null
    private var loader:Thread?=null
    companion object {
        @Volatile var loading=false
            private set
    }
    private var wasPaused=false
    private var started=false
    private val unplugged=object:BroadcastReceiver(){
        override fun onReceive(context:Context,intent:Intent){
            if(intent.action==AudioManager.ACTION_AUDIO_BECOMING_NOISY) pause(true)
        }
    }
    private fun pause(value:Boolean){
        LocalAudio.paused=value
        if(started && LocalAudio.playing) publish()
    }
    private fun end(){
        if(started) Lab.stopDemo=true
        loader?.interrupt()
        loader=null
        stopSelf()
    }
    override fun onCreate(){
        super.onCreate()
        launch=PendingIntent.getActivity(this,0,Intent(this,MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        session=MediaSession(this,"Vinyl Tone").apply {
            setSessionActivity(launch)
            setCallback(object:MediaSession.Callback(){
                override fun onPlay()=pause(false)
                override fun onPause()=pause(true)
                override fun onStop()=end()
                override fun onSkipToNext()=LocalAudio.move(1)
                override fun onSkipToPrevious()=LocalAudio.move(-1)
            })
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("playback","Vinyl Tone",NotificationManager.IMPORTANCE_LOW))
        registerReceiver(unplugged,IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
    }
    private fun action(id:String,label:String,icon:Int):Notification.Action {
        val intent=PendingIntent.getService(this,0,Intent(this,PlaybackService::class.java).setAction(id),
            PendingIntent.FLAG_IMMUTABLE)
        return Notification.Action.Builder(android.graphics.drawable.Icon.createWithResource(this,icon),label,intent).build()
    }
    private fun publish(){
        val paused=LocalAudio.paused
        current=LocalAudio.title
        wasPaused=paused
        position=LocalAudio.position
        art=LocalAudio.cover
        val total=LocalAudio.queue.size
        val prev=position>0
        val next=position+1<total
        val skips=(if(prev) PlaybackState.ACTION_SKIP_TO_PREVIOUS else 0L) or
            (if(next) PlaybackState.ACTION_SKIP_TO_NEXT else 0L)
        session.setMetadata(MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE,current)
            .putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART,art).build())
        session.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_STOP or skips)
            .setState(if(paused) PlaybackState.STATE_PAUSED else PlaybackState.STATE_PLAYING,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN,if(paused) 0f else 1f).build())
        val note=Notification.Builder(this,"playback").setSmallIcon(R.drawable.record)
            .setContentTitle(current).setContentText(if(total>1) "${position+1} / $total" else "Vinyl Tone").setContentIntent(launch)
            .setOnlyAlertOnce(true).setOngoing(!paused).setLargeIcon(art)
            .apply { if(prev) addAction(action("prev",Words["previousTrack"],android.R.drawable.ic_media_previous)) }
            .addAction(action("toggle",Words["playPause"],if(paused) android.R.drawable.ic_media_play else android.R.drawable.ic_media_pause))
            .apply { if(next) addAction(action("next",Words["nextTrack"],android.R.drawable.ic_media_next)) }
            .addAction(action("stop",Words["stop"],android.R.drawable.ic_delete))
            .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken).setShowActionsInCompactView(*if(prev && next) intArrayOf(0,1,2) else intArrayOf(0,1)))
            .build()
        startForeground(23,note,ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
    }
    private val monitor=object:Runnable{
        override fun run(){
            if(!LocalAudio.playing){ stopSelf(); return }
            if(current!=LocalAudio.title || wasPaused!=LocalAudio.paused || position!=LocalAudio.position || art!==LocalAudio.cover) publish()
            main.postDelayed(this,500)
        }
    }
    override fun onStartCommand(intent:Intent?,flags:Int,startId:Int):Int {
        when(intent?.action){
            "toggle" -> if(started) pause(!LocalAudio.paused) else stopSelf()
            "stop" -> end()
            "next","prev" -> if(started) LocalAudio.move(if(intent.action=="next") 1 else -1) else stopSelf()
            else -> if(!LocalAudio.playing && loader==null){
                main.removeCallbacks(monitor)
                started=false
                if(intent?.data==null || Lab.demo) stopSelf()
                else load(intent)
            }
        }
        return START_NOT_STICKY
    }
    private fun load(intent:Intent){
        loading=true
        val note=Notification.Builder(this,"playback").setSmallIcon(R.drawable.record)
            .setContentTitle(Words["loadingSongs"]).setContentIntent(launch)
            .addAction(action("stop",Words["stop"],android.R.drawable.ic_delete)).build()
        startForeground(23,note,ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        loader=Thread({
            val self=Thread.currentThread()
            val result=runCatching { Library.load(applicationContext,intent) }.getOrNull()
            main.post {
                if(loader!==self) return@post
                loader=null
                loading=false
                if(result==null || result.songs.isEmpty()){
                    Lab.status="emptySongs"
                    android.widget.Toast.makeText(this,Words["emptySongs"],android.widget.Toast.LENGTH_LONG).show()
                    stopSelf()
                    return@post
                }
                if(result.skipped>0) android.widget.Toast.makeText(this,
                    Words["skippedSongs"]+" · "+result.skipped,android.widget.Toast.LENGTH_LONG).show()
                LocalAudio.open(applicationContext,result.songs)
                started=LocalAudio.playing
                if(started){
                    session.isActive=true
                    publish()
                    main.postDelayed(monitor,350)
                } else stopSelf()
            }
        },"VinylLibrary").also { it.start() }
    }
    override fun onBind(intent:Intent?)=null
    override fun onDestroy(){
        if(started && LocalAudio.playing) Lab.stopDemo=true
        loader?.interrupt()
        loader=null
        loading=false
        main.removeCallbacks(monitor)
        unregisterReceiver(unplugged)
        session.release()
        super.onDestroy()
    }
}
