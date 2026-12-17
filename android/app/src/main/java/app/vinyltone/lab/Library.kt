package app.vinyltone.lab

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract as Docs
import android.provider.DocumentsContract.Document as Doc
import android.provider.OpenableColumns

data class Song @JvmOverloads constructor(val uri:Uri,val name:String,val stamp:Int=0,val offset:Double=0.0,val duration:Double=0.0,val folder:String="",val disc:Int=1,val number:Int=0,val album:String="",val surface:Int=0,val length:Double=0.0)
data class Selection(val songs:List<Song>,val skipped:Int=0)

object Library {
    private val extensions=setOf("mp3","m4a","flac","wav","ogg","opus","aac","amr","oga","aiff","alac","mka","wma")
    private val lists=setOf("m3u","m3u8","pls")
    fun load(context:Context,intent:Intent):Selection {
        val recordId=intent.getStringExtra("record")
        if(recordId!=null) {
            val record=Records.list(context).first { it.dir.name==recordId }
            return Selection(record.side(intent.getIntExtra("side",if(intent.getBooleanExtra("sideB",false))1 else 0)))
        }
        val resolver=context.contentResolver
        val root=requireNotNull(intent.data)
        if(!intent.getBooleanExtra("folder",false)){
            val clip=intent.clipData
            val uris=if(clip==null) listOf(root) else List(clip.itemCount){clip.getItemAt(it).uri}
            return Selection(uris.filterNotNull().map { uri ->
                val name=runCatching {
                    resolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
                        if(it.moveToFirst()) it.getString(0) else null
                    }
                }.getOrNull()
                Song(uri,name ?: uri.lastPathSegment?.substringAfterLast('/') ?: "Audio")
            })
        }

        val playlist=intent.clipData?.getItemAt(0)?.uri
        val entries=playlist?.let { requireNotNull(resolver.openInputStream(it)).use(Playlist::read) }
        val listId=playlist?.takeIf { it.authority==root.authority && Docs.isDocumentUri(context,it) }
            ?.let(Docs::getDocumentId)
        var base=""
        val pending=ArrayDeque<Pair<String,String>>()
        pending.add(Docs.getTreeDocumentId(root) to "")
        val visited=hashSetOf<String>()
        val songs=mutableMapOf<String,Song>()
        val fields=arrayOf(Doc.COLUMN_DOCUMENT_ID,Doc.COLUMN_DISPLAY_NAME,Doc.COLUMN_MIME_TYPE)
        while(pending.isNotEmpty()){
            val (parent,dir)=pending.removeFirst()
            if(!visited.add(parent)) continue
            val children=Docs.buildChildDocumentsUriUsingTree(root,parent)
            resolver.query(children,fields,null,null,null)?.use { cursor ->
                while(cursor.moveToNext()){
                    if(Thread.interrupted()) throw InterruptedException()
                    val id=cursor.getString(0) ?: continue
                    val name=cursor.getString(1) ?: continue
                    val mime=cursor.getString(2).orEmpty()
                    if(id==listId) base=dir
                    val path=if(dir.isEmpty()) name else "$dir/$name"
                    val ext=name.substringAfterLast('.',"").lowercase()
                    if(mime==Doc.MIME_TYPE_DIR) pending.add(id to path)
                    else if(ext !in lists && (ext in extensions || mime.startsWith("audio/")))
                        songs[path]=Song(Docs.buildDocumentUriUsingTree(root,id),name,folder=dir)
                }
            }
        }
        if(entries==null) return Selection(songs.keys.sortedWith(Playlist::compare).map { songs.getValue(it) })
        val queue=entries.mapNotNull { entry ->
            Playlist.resolve(base,entry)?.let { path ->
                songs[path] ?: songs[Uri.decode(path)]
            }
        }
        return Selection(queue,entries.size-queue.size)
    }
}
