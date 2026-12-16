package app.vinyltone.lab

import android.content.Context
import android.graphics.*
import android.view.View
import kotlin.math.*

class CurveView(context:Context):View(context) {
    var selected=0
    var bands=Lab.settings.bands
        set(value){field=value; values=Engine.response(Equalization.pack(value)); invalidate()}
    private var values=Engine.response(Equalization.pack(bands))
    private val p=Paint(Paint.ANTI_ALIAS_FLAG)
    private val path=Path()
    override fun onDraw(c:Canvas){
        val w=width.toFloat()
        val h=height.toFloat()
        p.strokeWidth=2f
        p.textSize=resources.displayMetrics.density*11
        p.color=0x403f8888
        for(i in 1..5) c.drawLine(0f,h*i/6,w,h*i/6,p)
        for(i in 0..3){
            p.color=0x44ffffff
            c.drawLine(i*w/3,0f,i*w/3,h,p)
            p.color=0xffadb1b2.toInt()
            c.drawText(listOf("20","200","2k","20k")[i],i*w/3-(if(i==3) p.textSize*2 else 0f),h-6,p)
        }
        path.reset()
        values.forEachIndexed { i,v->
            val y=h*(.5f-v/32)
            if(i==0)path.moveTo(0f,y) else path.lineTo(i*w/160,y)
        }
        p.style=Paint.Style.STROKE
        p.strokeWidth=4f
        p.color=0xffefb16b.toInt()
        c.drawPath(path,p)
        p.style=Paint.Style.FILL
        bands.forEachIndexed { i,b->
            p.color=if(!b.enabled) Color.GRAY else if(i==selected) Color.WHITE else 0xffefb16b.toInt()
            c.drawCircle(w*log10(b.hz/20f)/3,h*(.5f-b.gain/32),if(i==selected) 14f else 8f,p)
        }
    }
}

fun loadSettings(p:android.content.SharedPreferences):Settings {
    val bands=runCatching {
        val v=p.getString("bands","")!!.split(",").map { it.toFloat() }
        List(5){ i->val n=i*5;Band(v[n+1].toInt(),v[n+2],v[n+3],v[n].toInt(),v[n+4]>0)}
    }.getOrDefault(Equalization.presets[3])
    return Settings(p.getInt("profile",1),p.getFloat("amount",.65f),p.getFloat("noise",.15f),
        p.getInt("tube",1),p.getFloat("drive",.45f),p.getBoolean("eq",false),false,bands)
}

fun saveSettings(p:android.content.SharedPreferences,s:Settings){
    p.edit().putInt("profile",s.profile).putFloat("amount",s.amount).putFloat("noise",s.noise)
        .putInt("tube",s.tube).putFloat("drive",s.drive).putBoolean("eq",s.eq)
        .putString("bands",Equalization.pack(s.bands).joinToString(",")).apply()
}

// RMS bar and 1.5 s peak hold for each L/R channel, relative to digital full scale.
class Meters(context:Context):View(context){
    private val paint=Paint(Paint.ANTI_ALIAS_FLAG)
    private val peak=FloatArray(4)
    private val until=LongArray(4)
    private fun scaled(x:Float)=(1f+log10(x.coerceAtLeast(.001f))/3f).coerceIn(0f,1f)
    override fun onDraw(c:Canvas){
        val now=android.os.SystemClock.uptimeMillis()
        val data=Lab.reading
        val length=width.toFloat()
        val unit=height/6f
        for(i in 0..3){
            val y=(i+i/2)*unit
            val p=data?.peak?.get(i) ?: 0f
            if(data==null || now>until[i] || p>=peak[i]){
                peak[i]=p
                until[i]=now+1500
            }
            paint.color=0xff383938.toInt()
            c.drawRoundRect(0f,y,length,y+unit*.72f,3f,3f,paint)
            if(data!=null){
                paint.color=0x6cf2b675
                c.drawRect(0f,y,length*scaled(p),y+unit*.72f,paint)
                paint.color=if(i<2)0xff8fdec7.toInt() else 0xfff2b675.toInt()
                c.drawRect(0f,y,length*scaled(data.rms[i]),y+unit*.72f,paint)
                val mark=length*scaled(peak[i])
                if(peak[i]>1)paint.color=Color.RED
                if(mark>0)c.drawRect(mark-4,y,mark,y+unit*.72f,paint)
            }
        }
    }
}
