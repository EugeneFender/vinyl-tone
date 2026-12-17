package app.vinyltone.lab

import android.content.Context
import android.graphics.Bitmap
import android.media.*
import android.net.Uri
import java.nio.ByteBuffer
import java.nio.ByteOrder

// Stream through the existing DSP. Only the current codec buffer is held in memory.
object LocalAudio {
    @Volatile var playing = false
    @Volatile var paused = false
    @Volatile var title = ""
    @Volatile var cover: Bitmap? = null

    @Volatile var queue:List<Song> = emptyList()
        private set
    private val cursor=QueuePosition()
    val position get()=cursor.current().index

    fun move(delta:Int) { if(playing) cursor.move(delta) }
    fun select(index:Int) {
        if(playing) cursor.select(index)
    }

    fun open(context:Context,songs:List<Song>) {
        if (songs.isEmpty() || Lab.demo) return
        val manager=context.getSystemService(AudioManager::class.java)
        val attr=AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
        val focus=AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN).setAudioAttributes(attr)
            .setOnAudioFocusChangeListener { if (it<0 && playing) Lab.stopDemo=true }.build()
        if (manager.requestAudioFocus(focus)!=AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            Lab.status="Audio focus ×"
            return
        }
        Lab.demo=true
        Lab.stopDemo=false
        paused=false
        if(songs.first().album.isEmpty())Surface.size=12
        queue=songs
        cursor.reset(songs.size)
        title=songs.first().name
        cover=null
        playing=true
        Thread({
            try {
                while(!Lab.stopDemo) {
                    val entry=cursor.current()
                    val song=songs.getOrNull(entry.index) ?: break
                    title=song.name
                    cover=null
                    Lab.status="…"
                    try {
                        decode(context,song,attr,entry)
                        Lab.status="Vinyl Tone · ■"
                    } catch(e:Exception) {
                        Lab.status="Audio × "+e.javaClass.simpleName
                    }
                    Lab.reading=null
                    cursor.finished(entry)
                }
            } finally {
                manager.abandonAudioFocusRequest(focus)
                playing=false
                cover=null
                queue=emptyList()
                Lab.reading=null
                Lab.demo=false
            }
        },"VinylFile").start()
    }

    private fun decode(context:Context,song:Song,attr:AudioAttributes,entry:QueuePosition.Entry) {
        val uri=song.uri
        fun active() = !Lab.stopDemo && cursor.current()===entry
        val extractor=MediaExtractor()
        var decoder:MediaCodec?=null
        var track:AudioTrack?=null
        var heard=0L
        var hz=0
        fun checkpoint(force:Boolean){
            if(hz==0 || song.album.isEmpty())return
            val now=track?.playbackHeadPosition?.toLong() ?: return
            if(now>heard && (force || heard==0L || now-heard>=hz*5)){
                Surface.log(context,song,(now-heard).toDouble()/hz,heard==0L)
                heard=now
            }
        }
        try {
            runCatching {
                val meta=MediaMetadataRetriever()
                try {
                    meta.setDataSource(context,uri)
                    title=meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE) ?: title
                    cover=meta.embeddedPicture?.let { data ->
                        val opts=android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds=true }
                        android.graphics.BitmapFactory.decodeByteArray(data,0,data.size,opts)
                        while (maxOf(opts.outWidth,opts.outHeight)/opts.inSampleSize>640) opts.inSampleSize*=2
                        opts.inJustDecodeBounds=false
                        android.graphics.BitmapFactory.decodeByteArray(data,0,data.size,opts)
                    }
                } finally { meta.release() }
            }
            extractor.setDataSource(context,uri,null)
            val index=(0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/")==true
            }
            extractor.selectTrack(index)
            val format=extractor.getTrackFormat(index)
            val codec=MediaCodec.createDecoderByType(requireNotNull(format.getString(MediaFormat.KEY_MIME)))
            decoder=codec
            codec.configure(format,null,null,0)
            codec.start()
            var inputEnd=false
            var outputEnd=false
            var buffer:ByteBuffer?=null
            var slot=-1
            var channels=0
            var floatPcm=false
            var rate=0
            val info=MediaCodec.BufferInfo()
            fun next():Boolean {
                while (active()) {
                    if (paused) {
                        track?.pause(); checkpoint(true)
                        while (paused && active()) Thread.sleep(40)
                        if (!active()) return false
                        track?.play()
                    }
                    if (buffer?.hasRemaining()==true) return true
                    if (slot>=0) codec.releaseOutputBuffer(slot,false)
                    slot=-1
                    if (outputEnd) return false
                    if (!inputEnd) {
                        val i=codec.dequeueInputBuffer(2000)
                        if (i>=0) {
                            val n=extractor.readSampleData(requireNotNull(codec.getInputBuffer(i)),0)
                            inputEnd=n<0
                            codec.queueInputBuffer(i,0,maxOf(n,0),maxOf(0L,extractor.sampleTime),
                                if(inputEnd) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                            if (!inputEnd) extractor.advance()
                        }
                    }
                    slot=codec.dequeueOutputBuffer(info,5000)
                    if (slot>=0) {
                        outputEnd=info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM!=0
                        if (info.size==0) continue
                        val fmt=codec.outputFormat
                        val sr=fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        require((rate==0 || rate==sr) && sr in 16000..192000)
                        rate=sr
                        channels=fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        require(channels in 1..2)
                        val enc=fmt.getInteger(MediaFormat.KEY_PCM_ENCODING,AudioFormat.ENCODING_PCM_16BIT)
                        require(enc==AudioFormat.ENCODING_PCM_FLOAT || enc==AudioFormat.ENCODING_PCM_16BIT)
                        floatPcm=enc==AudioFormat.ENCODING_PCM_FLOAT
                        buffer=requireNotNull(codec.getOutputBuffer(slot)).order(ByteOrder.nativeOrder())
                    }
                }
                return false
            }
            if (next()) {
                val audio=AudioTrack.Builder().setAudioAttributes(attr).setAudioFormat(AudioFormat.Builder()
                    .setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                    .setEncoding(AudioFormat.ENCODING_PCM_FLOAT).build()).build()
                track=audio; hz=rate
                Lab.status="Vinyl Tone · $rate Hz"
                audio.play()
                var frames=0L
                Lab.process({ active() && next() }, { pcm ->
                    val data=buffer!!
                    val n=minOf(pcm.size/2,data.remaining()/channels/(if(floatPcm)4 else 2))
                    fun sample()=if(floatPcm) data.float else data.short/32768f
                    repeat(n) { i ->
                        pcm[2*i]=sample()
                        pcm[2*i+1]=if(channels==1) pcm[2*i] else sample()
                    }
                    frames+=n; checkpoint(false)
                    n*2
                },audio,if(song.duration>0) song else song.copy(stamp=uri.toString().hashCode(),
                    duration=if(format.containsKey(MediaFormat.KEY_DURATION))format.getLong(MediaFormat.KEY_DURATION)/1e6 else 0.0))
                val until=android.os.SystemClock.elapsedRealtime()+1200
                while (active() && audio.playbackHeadPosition.toLong()<frames &&
                    android.os.SystemClock.elapsedRealtime()<until) Thread.sleep(10)
            }
        } finally {
            checkpoint(true); track?.release()
            decoder?.release()
            extractor.release()
        }
    }
}
