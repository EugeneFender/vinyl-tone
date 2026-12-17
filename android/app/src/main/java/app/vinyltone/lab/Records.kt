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
    val cut=Cut(durations,tracks.map{it.disc},title)
    val split get()=cut.sides.first().size
    fun side(b:Boolean)=side(if(b)1 else 0)
    fun side(index:Int):List<Song> {
        val ids=cut.sides[index]
        val side=ids.map{tracks[it]}
        val times=ids.map{durations[it]}
        val indexOfDisc=index/2
        val discTime=cut.duration(index/2)
        val length=times.sum()
        var time=0.0
        return side.mapIndexed { index,song ->
            val offset=time
            time+=times[index]
            song.copy(stamp=stamp,offset=offset,duration=length,album=dir.name,surface=indexOfDisc,length=discTime)
        }
    }
}

object Records {
    private fun root(c:Context)=File(c.filesDir,"Records")
    fun list(c:Context)=root(c).listFiles().orEmpty().filter {it.isDirectory && !it.name.startsWith(".")}
        .mapNotNull { runCatching{read(c,it)}.getOrNull() }.sortedBy {it.title.lowercase()}
    private fun read(c:Context,dir:File):Record {
        val meta=JSONObject(File(dir,"record.json").readText())
        val items=meta.getJSONArray("tracks")
        val tracks=List(items.length()){ i->
            val entry=items.getJSONObject(i)
            Song(Uri.fromFile(File(dir,i.toString())),entry.getString("name"),disc=entry.optInt("disc",1))
        }
        return Record(dir,meta.getString("title"),tracks,List(items.length()){items.getJSONObject(it).getDouble("seconds")}).also{record->
            Edition.decode(c.getSharedPreferences(dir.name,0).getString("edition",null))?.let(record.cut::overrideEdition)
        }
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
                    if(i==0)media.embeddedPicture?.let { File(tmp,"cover").writeBytes(it) }
                    items.put(JSONObject().put("disc",song.disc).put("name",song.name).put("seconds",ms/1000.0))
                } finally {media.release()}
            }
            File(tmp,"record.json").writeText(JSONObject().put("title",title).put("tracks",items).toString())
            val prefs=c.getSharedPreferences(id,0)
            prefs.edit().putInt("disc",disc).apply()
            saveSettings(prefs,Lab.settings)
            Lab.groove.copy(wear=0f).save(prefs)
            check(tmp.renameTo(target))
            return read(c,target)
        } finally {tmp.deleteRecursively()}
    }
}
