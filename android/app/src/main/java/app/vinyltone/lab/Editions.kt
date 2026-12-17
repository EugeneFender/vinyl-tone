package app.vinyltone.lab

import android.app.Activity
import android.app.AlertDialog
import android.widget.*
import org.json.JSONObject
import org.json.JSONArray
import java.io.File
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import javax.net.ssl.HttpsURLConnection
import android.os.SystemClock

data class Edition(val kind:String,val size:Int,val rpm:Int,val layout:String){
    fun encode()=listOf(kind,size,rpm,layout).joinToString("|")
    companion object{
        fun decode(value:String?)=runCatching{
            val p=requireNotNull(value).split('|')
            Edition(p[0],p[1].toInt(),p[2].toInt(),p[3])
        }.getOrNull()
    }
}

data class Pressing(val id:String,val label:String,val kind:String?,val size:Int?,val rpm:Int?,val layout:String)

object Catalogue {
    private const val base="https://musicbrainz.org/ws/2/release/"
    private var last=-2000L
    @Synchronized private fun get(cache:File,url:String):JSONObject {
        val key=MessageDigest.getInstance("SHA-256").digest(url.toByteArray()).joinToString(""){"%02x".format(it)}
        val file=File(cache,"mb-$key")
        val previous=runCatching{JSONObject(file.readText())}.getOrNull()
        if(previous!=null && System.currentTimeMillis()-file.lastModified() in 0L..604800000L)return previous
        Thread.sleep((1100-(SystemClock.elapsedRealtime()-last)).coerceAtLeast(0L))
        last=SystemClock.elapsedRealtime()
        val connection=URL(url).openConnection() as HttpsURLConnection
        try {
            connection.connectTimeout=9000
            connection.readTimeout=12000
            connection.instanceFollowRedirects=false
            connection.setRequestProperty("User-Agent","VinylTone/0.10.0 (https://github.com/EugeneFender/vinyl-tone)")
            check(connection.responseCode==200)
            val data=connection.inputStream.use { input ->
                val out=java.io.ByteArrayOutputStream()
                val buffer=ByteArray(8192)
                while(true){
                    val n=input.read(buffer)
                    if(n<0)break
                    check(out.size()+n<=4194304)
                    out.write(buffer,0,n)
                }
                out.toString("UTF-8")
            }
            val result=JSONObject(data)
            check(result.has("media") || result.has("releases"))
            runCatching{
                val temp=File(cache,"mb-$key.tmp")
                temp.writeText(data)
                temp.renameTo(file)
            }
            return result
        } catch(e:Exception){return previous ?: throw e}
        finally{connection.disconnect()}
    }
    fun parse(r:JSONObject,total:Int):Pressing?{
        val id=r.optString("id")
        if(!id.matches(Regex("[a-f0-9-]{36}")))return null
        val media=r.optJSONArray("media") ?: return null
        val discs=List(media.length()){media.getJSONObject(it)}
        val formats=discs.map{it.optString("format")}
        if(discs.isEmpty() || formats.any{!it.contains("Vinyl",true)})return null
        val counts=discs.map{it.optInt("track-count")}
        if(counts.any{it<=0} || counts.sum()!=total)return null
        val sizes=formats.mapNotNull{it.substringBefore('"').toIntOrNull()}.distinct()
        if(sizes.size>1)return null
        val kind=when(val k=r.optJSONObject("release-group")?.optString("primary-type")){
            "Album"->"LP"
            "Single","EP"->k
            else->null
        }
        val note=r.optString("disambiguation")
        val rpm=Regex("(?i)\\b(33|45|78)(?:[ ⅓./13]*)\\s*rpm\\b").find(formats.joinToString()+" "+note)
            ?.groupValues?.get(1)?.let{listOf("33","45","78").indexOf(it)}
        val credit=r.optJSONArray("artist-credit")?.optJSONObject(0)?.optString("name") ?: ""
        val label=listOf(credit,r.optString("title"),r.optString("date"),r.optString("country"),
            "${discs.size} × ${formats.first()}",note,id.take(8)).filter{it.isNotBlank() && it!="null"}.joinToString(" · ")
        val layout=discs.mapIndexed { i,d->
            val tracks=d.optJSONArray("tracks") ?: JSONArray()
            val marks=List(tracks.length()){tracks.getJSONObject(it).optString("number").uppercase()}
            val n=counts[i]
            if(marks.size!=n || marks.any{!it.matches(Regex("[A-Z]([ .-]*[0-9]+)?"))})n.toString()
            else{
                val a=marks.takeWhile{it.first()==marks.first().first()}.size
                if(marks.drop(a).map{it.first()}.distinct().size>1)n.toString() else "$a+${n-a}"
            }
        }.joinToString(",")
        return Pressing(id,label,kind,sizes.singleOrNull()?.takeIf{it in listOf(7,10,12)},rpm,layout)
    }
    fun search(cache:File,album:String,artist:String,count:Int):List<Pressing>{
        val q="release:"+JSONObject.quote(album)+" AND tracks:$count"+
            if(artist.isEmpty())"" else " AND artist:"+JSONObject.quote(artist)
        val rows=get(cache,base+"?query="+URLEncoder.encode(q,"UTF-8")+"&fmt=json&limit=100").getJSONArray("releases")
        return List(rows.length()){parse(rows.getJSONObject(it),count)}.filterNotNull()
    }
    fun detail(cache:File,p:Pressing,count:Int):Pressing{
        val data=get(cache,base+p.id+"?fmt=json&inc=recordings")
        val d=parse(data,count)?.takeIf{it.id==p.id} ?: return p
        return p.copy(layout=d.layout,rpm=d.rpm ?: p.rpm)
    }
}

class EditionDialog(private val host:Activity,private val r:Record,private val saved:()->Unit){
    private fun t(s:String)=Words[s]
    private fun dialog()=AlertDialog.Builder(host).setNegativeButton(android.R.string.cancel,null)
    private fun toast(s:String)=Toast.makeText(host,t(s),Toast.LENGTH_LONG).show()
    private fun <T> load(work:()->T,done:(T)->Unit){
        val progress=dialog().setMessage(t("edBusy")).show()
        Thread{
            val result=runCatching(work)
            host.runOnUiThread{
                if(!host.isDestroyed && !host.isFinishing && progress.isShowing){
                    progress.dismiss()
                    result.fold(done){toast("edError")}
                }
            }
        }.start()
    }
    private fun form()=LinearLayout(host).apply{
        orientation=LinearLayout.VERTICAL
        val gap=(20*resources.displayMetrics.density).toInt()
        setPadding(gap,0,gap,0)
    }
    private fun LinearLayout.field(hintKey:String,initial:String):EditText{
        val field=EditText(host).apply{hint=t(hintKey);setText(initial);setSingleLine()}
        addView(field);return field
    }
    private fun search(){
        val box=form()
        val name=box.field("edAlbum",r.title.substringAfter(" — "))
        val artist=box.field("edArtist",r.title.substringBefore(" — ",""))
        dialog().setTitle("MusicBrainz").setMessage(t("edSearch")).setView(box).setPositiveButton("OK"){_,_->
            val album=name.text.toString().trim()
            val credit=artist.text.toString().trim()
            if(album.isEmpty())return@setPositiveButton
            load({Catalogue.search(host.cacheDir,album,credit,r.tracks.size)}){rows->
                if(rows.isEmpty())toast("edNone")
                else dialog().setTitle("MusicBrainz").setItems(rows.map{it.label}.toTypedArray()){_,i->
                    load({runCatching{Catalogue.detail(host.cacheDir,rows[i],r.tracks.size)}.getOrDefault(rows[i])}){show(it)}
                }.show()
            }
        }.show()
    }
    fun show(p:Pressing?=null){
        val box=form()
        fun select(values:List<String>,index:Int):Spinner{
            val spinner=Spinner(host)
            spinner.adapter=ArrayAdapter(host,android.R.layout.simple_spinner_dropdown_item,values)
            spinner.setSelection(index)
            box.addView(spinner)
            return spinner
        }
        val kinds=listOf("Single","EP","LP")
        val sizes=listOf(7,10,12)
        val kind=select(kinds,kinds.indexOf(p?.kind ?: r.cut.kind))
        val size=select(sizes.map{"$it″"},sizes.indexOf(p?.size ?: r.cut.size))
        val rpm=select(listOf("33⅓ RPM","45 RPM","78 RPM"),p?.rpm ?: r.cut.rpm)
        val counts=r.cut.resolve(p?.layout ?: r.cut.layout()) ?: return toast("edInvalid")
        box.addView(TextView(host).apply{text=t("edHint")})
        val field=box.field("edSides",counts)
        val builder=dialog().setTitle(t("edTitle")).setView(ScrollView(host).apply{addView(box)})
            .setNeutralButton("MusicBrainz"){_,_->search()}.setPositiveButton(t("edSave"),null)
        val prefs=host.getSharedPreferences(r.dir.name,0)
        val label=p?.label ?: prefs.getString("editionLabel","").orEmpty()
        val estimated=p!=null && (p.rpm==null || p.size==null || p.kind==null || p.layout.split(',').any{'+' !in it})
        if(label.isNotEmpty())builder.setMessage(label+if(estimated)"\n"+t("edEstimate") else "")
        val view=builder.show()
        view.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener{
            val layout=r.cut.resolve(field.text.toString())
            if(layout==null){field.error=t("edInvalid");return@setOnClickListener}
            if(LocalAudio.queue.any{it.album==r.dir.name} || !r.dir.exists()){toast("stopFirst");return@setOnClickListener}
            val edition=Edition(kinds[kind.selectedItemPosition],sizes[size.selectedItemPosition],rpm.selectedItemPosition,layout)
            prefs.edit().putString("edition",edition.encode()).putString("editionLabel",label).apply()
            view.dismiss();saved()
        }
    }
}
