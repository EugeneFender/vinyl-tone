package app.vinyltone.lab

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

data class GrooveSetup(val rpm:Int=0,val pickup:Int=1,val wear:Float=.28f) {
    val degrees:Int get()=intArrayOf(200,270,468)[rpm]
    fun save(p:android.content.SharedPreferences) {
        p.edit().putInt("rpm",rpm).putInt("pickup",pickup).putFloat("wear",wear).apply()
    }
    companion object {
        fun load(p:android.content.SharedPreferences)=GrooveSetup(p.getInt("rpm",0).coerceIn(0,2),
            p.getInt("pickup",1).coerceIn(0,2),p.getFloat("wear",.28f).coerceIn(0f,1f))
    }
}

class Record(val dir:File,val title:String,val tracks:List<Song>,val durations:List<Double>) {
    val stamp get()=dir.name.hashCode()
    val split:Int by lazy {
        val half=durations.sum()/2
        var sum=0.0
        (1 until durations.size).minByOrNull { i-> sum+=durations[i-1]; kotlin.math.abs(sum-half) } ?: tracks.size
    }
    fun side(b:Boolean):List<Song> {
        val side=if(b)tracks.drop(split) else tracks.take(split)
        val times=if(b)durations.drop(split) else durations.take(split)
        val length=times.sum()
        var time=0.0
        return side.mapIndexed { index,song ->
            val offset=time
            time+=times[index]
            song.copy(stamp=stamp,offset=offset,duration=length)
        }
    }
}

object Records {
    private fun root(c:Context)=File(c.filesDir,"Records")
    fun list(c:Context)=root(c).listFiles().orEmpty().filter {it.isDirectory && !it.name.startsWith(".")}
        .mapNotNull { runCatching{read(it)}.getOrNull() }.sortedBy {it.title.lowercase()}
    private fun read(dir:File):Record {
        val meta=JSONObject(File(dir,"record.json").readText())
        val items=meta.getJSONArray("tracks")
        val tracks=List(items.length()){ i->
            val entry=items.getJSONObject(i)
            Song(Uri.fromFile(File(dir,i.toString())),entry.getString("name"))
        }
        return Record(dir,meta.getString("title"),tracks,List(items.length()){items.getJSONObject(it).getDouble("seconds")})
    }
    fun save(c:Context,source:List<Song>,title:String,disc:Int):Record {
        require(source.isNotEmpty())
        val id=UUID.randomUUID().toString()
        val tmp=File(root(c),".$id")
        val target=File(root(c),id)
        check(tmp.mkdirs())
        try {
            val items=JSONArray()
            source.forEachIndexed { i,song->
                val dest=File(tmp,i.toString())
                requireNotNull(c.contentResolver.openInputStream(song.uri)).use { input->
                    dest.outputStream().use {input.copyTo(it)}
                }
                val media=MediaMetadataRetriever()
                try {
                    media.setDataSource(dest.path)
                    val ms=requireNotNull(media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)).toLong()
                    require(ms>0)
                    items.put(JSONObject().put("name",song.name).put("seconds",ms/1000.0))
                } finally {media.release()}
            }
            File(tmp,"record.json").writeText(JSONObject().put("title",title).put("tracks",items).toString())
            val prefs=c.getSharedPreferences(id,0)
            prefs.edit().putInt("disc",disc).apply()
            saveSettings(prefs,Lab.settings)
            Lab.groove.save(prefs)
            check(tmp.renameTo(target))
            return read(target)
        } finally {tmp.deleteRecursively()}
    }
}
