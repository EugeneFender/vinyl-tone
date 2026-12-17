package app.vinyltone.lab

import android.content.Context
import android.media.MediaMetadataRetriever as Meta
import kotlin.math.abs

class Cut(val times:List<Double>,val discs:List<Int>,title:String) {
    val groups=times.indices.groupBy{discs.getOrNull(it) ?: 1}.values
    val total=times.sum()
    var kind=when {
        Regex("(?i)\\b(single|сингл|单曲)\\b").containsMatchIn(title)->"Single"
        Regex("(?i)\\bEP\\b").containsMatchIn(title)->"EP"
        groups.size>1 || Regex("(?i)\\b(LP|album|альбом)\\b").containsMatchIn(title)->"LP"
        times.size<=3 && total<=720->"Single"
        times.size<=6 && total<=1800->"EP"
        else->"LP"
    }
    var size=when {
        kind=="LP"->12
        kind=="Single" && total<=720 && times.all{it<=360}->7
        total<=1200->10
        else->12
    }
    var rpm=if(kind=="LP" || total>(if(size==10)960 else 1800))0 else 1
    val limit=if(size==7)360 else if(size==10)if(rpm==1)480 else 720 else if(rpm==1)900 else 1380
    val sides=mutableListOf<List<Int>>()
    init {
        for(group in groups){
            if(sides.size%2!=0)sides.add(emptyList())
            val n=group.size
            val need=IntArray(n+1)
            val end=IntArray(n)
            var right=n
            var sum=0.0
            for(i in n-1 downTo 0){
                sum+=times[group[i]]
                while(sum>limit && right>i+1)sum-=times[group[--right]]
                end[i]=right
                need[i]=1+need[right]
            }
            var count=if(groups.size>1)minOf(n,2) else minOf(n,2*((need[0]+1)/2))
            var left=group.sumOf{times[it]}
            var start=0
            while(count>0){
                var best=start+1
                var distance=Double.MAX_VALUE
                var length=0.0
                for(j in start+1..minOf(if(groups.size>1)n else end[start],n-count+1)){
                    length+=times[group[j-1]]
                    if(groups.size==1 && need[j]>=count || count==1 && j!=n)continue
                    val d=abs(length-left/count)
                    if(d<distance){distance=d;best=j}
                }
                val side=group.subList(start,best)
                sides.add(side)
                left-=side.sumOf{times[it]}
                start=best
                count--
            }
        }
    }
    fun layout()=sides.chunked(2).joinToString(","){it.first().size.toString()+"+"+(it.getOrNull(1)?.size ?: 0)}
    fun resolve(text:String):String?{
        var start=0
        val result=mutableListOf<String>()
        for(pair in text.replace(" ","").split(',')){
            if(!pair.matches(Regex("[0-9]{1,7}([+][0-9]{1,7})?")))return null
            val n=pair.substringBefore('+').toInt()
            val b=pair.substringAfter('+',"0").toInt()
            if(n<=0 || start+n+b>times.size)return null
            if('+' in pair)result.add("$n+$b")
            else{
                val half=times.subList(start,start+n).sum()/2
                var sum=0.0
                var best=1
                var distance=Double.MAX_VALUE
                for(i in 1 until n){
                    sum+=times[start+i-1]
                    if(abs(half-sum)<distance){best=i;distance=abs(half-sum)}
                }
                result.add("$best+${n-best}")
            }
            start+=n+b
        }
        return result.joinToString(",").takeIf{start==times.size}
    }
    fun overrideEdition(e:Edition){
        if(e.kind !in listOf("Single","EP","LP") || e.size !in listOf(7,10,12) || e.rpm !in 0..2)return
        val parts=resolve(e.layout) ?: return
        kind=e.kind;size=e.size;rpm=e.rpm
        sides.clear()
        var start=0
        for(n in parts.split('+',',').map{it.toInt()}){
            sides.add((start until start+n).toList())
            start+=n
        }
        if(sides.last().isEmpty())sides.removeAt(sides.lastIndex)
    }
    fun duration(d:Int)=sides.drop(d*2).take(2).flatten().sumOf{times[it]}
}

object Discography {
    private val folder=Regex("(?i)^(?:cd|disc|disk|диск|vinyl)[ ._-]*(\\d+)$")
    fun import(c:Context,songs:List<Song>,color:Int){
        val releases=linkedMapOf<Pair<String,String>,MutableList<Song>>()
        for(s in songs){
            val meta=Meta()
            try {
                meta.setDataSource(c,s.uri)
                fun tag(k:Int)=meta.extractMetadata(k)?.trim()?.takeIf{it.isNotEmpty()}
                val cd=folder.matchEntire(s.folder.substringAfterLast('/'))
                val base=if(cd==null)s.folder else s.folder.substringBeforeLast('/',"")
                val title=tag(Meta.METADATA_KEY_ALBUM) ?: base.substringAfterLast('/').ifBlank{"LP"}
                val artist=tag(Meta.METADATA_KEY_ALBUMARTIST)
                val disc=tag(Meta.METADATA_KEY_DISC_NUMBER)?.substringBefore('/')?.toIntOrNull()
                val track=tag(Meta.METADATA_KEY_CD_TRACK_NUMBER)?.substringBefore('/')?.toIntOrNull()
                releases.getOrPut(base to listOfNotNull(artist,title).joinToString(" — ")){mutableListOf()}
                    .add(s.copy(disc=cd?.groupValues?.get(1)?.toIntOrNull() ?: disc ?: 1,number=track ?: 0))
            }catch(_:IllegalArgumentException){}finally{meta.release()}
        }
        require(releases.isNotEmpty())
        for((key,tracks) in releases)Records.save(c,tracks.sortedWith(compareBy({it.disc},{it.number})),key.second,color)
    }
}

object Surface {
    @Volatile var size=12
    val scale get()=size/12f
    val speed get()=listOf("33 ⅓","45","78")[Lab.groove.rpm]
    var brush=-1f
    fun log(c:Context,s:Song,seconds:Double,first:Boolean) {
        if(s.album.isEmpty() || seconds<=0 || s.length<=0)return
        val p=c.getSharedPreferences(s.album,0)
        val key="wear."+s.surface
        val wear=(p.getFloat(key,p.getFloat("wear",0f))+.01*seconds/s.length).coerceAtMost(1.0).toFloat()
        val edit=p.edit().putFloat(key,wear)
        if(first){
            val line=java.text.DateFormat.getDateTimeInstance(3,3).format(java.util.Date())+" · "+s.name
            edit.putInt("plays",p.getInt("plays",0)+1).putString("history",(line+"\n"+p.getString("history","")).lines().take(100).joinToString("\n"))
        }
        edit.apply()
        if(LocalAudio.queue.firstOrNull()?.album==s.album)Lab.groove=Lab.groove.copy(wear=wear)
    }
}
